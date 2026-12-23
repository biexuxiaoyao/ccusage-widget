'use strict';
// Contract tests for merge-usage.js (phase 1a). Run: node --test scripts/
const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const MERGE = path.join(__dirname, 'merge-usage.js');
const pad = (n) => String(n).padStart(2, '0');
const todayISO = (() => {
  const d = new Date();
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
})();

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'merge-usage-test-'));
const write = (name, obj) => {
  const p = path.join(tmp, name);
  fs.writeFileSync(p, typeof obj === 'string' ? obj : JSON.stringify(obj));
  return p;
};

// Run merge-usage.js with the six standard inputs and return parsed stdout.
const runMerge = (inputs, daily30) => {
  const args = [
    inputs.daily ?? write(`d1-${Math.random()}.json`, { daily: [] }),
    inputs.weekly ?? write(`w-${Math.random()}.json`, { weekly: [] }),
    inputs.monthly ?? write(`m-${Math.random()}.json`, { monthly: [] }),
    inputs.agents ?? write(`a-${Math.random()}.json`, { monthly: [] }),
    inputs.daily7 ?? write(`d7-${Math.random()}.json`, { daily: [] }),
  ];
  if (daily30 !== undefined) args.push(daily30);
  const stdout = execFileSync('node', [MERGE, ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  return JSON.parse(stdout);
};

const goodInputs = () => ({
  daily: write(`gd1-${Math.random()}.json`, { daily: [{ period: todayISO, totalCost: 5.5, totalTokens: 1234 }] }),
  weekly: write(`gw-${Math.random()}.json`, { weekly: [{ period: '2026-12-21', totalCost: 20, totalTokens: 5000 }] }),
  monthly: write(`gm-${Math.random()}.json`, { monthly: [{ period: '2026-12', totalCost: 100, totalTokens: 20000 }] }),
  agents: write(`ga-${Math.random()}.json`, {
    monthly: [{ period: '2026-12', agents: [{ agent: 'B', totalCost: 40, totalTokens: 8000 }, { agent: 'A', totalCost: 60, totalTokens: 12000 }] }],
  }),
  daily7: write(`gd7-${Math.random()}.json`, { daily: [{ period: '2026-12-23', totalCost: 3, totalTokens: 700 }] }),
});

test('normal merge: values pass through, agents sorted by cost desc', () => {
  const out = runMerge(goodInputs());
  assert.deepStrictEqual(out.today, { period: todayISO, cost: 5.5, tokens: 1234 });
  assert.deepStrictEqual(out.week, { period: '2026-12-21', cost: 20, tokens: 5000 });
  assert.deepStrictEqual(out.month, { period: '2026-12', cost: 100, tokens: 20000 });
  assert.deepStrictEqual(out.agents.map((a) => a.name), ['A', 'B']);
  assert.strictEqual(out.degraded, undefined);
});

test('empty daily array degrades today to zero, not a throw', () => {
  const inputs = goodInputs();
  inputs.daily = write(`ed1-${Math.random()}.json`, { daily: [] });
  const out = runMerge(inputs);
  assert.deepStrictEqual(out.today, { period: todayISO, cost: 0, tokens: 0 });
  assert.strictEqual(out.degraded, true);
});

test('stale first row (yesterday) degrades today instead of misreporting', () => {
  const inputs = goodInputs();
  const yesterday = new Date(Date.now() - 86400000);
  const yISO = `${yesterday.getFullYear()}-${pad(yesterday.getMonth() + 1)}-${pad(yesterday.getDate())}`;
  inputs.daily = write(`sd1-${Math.random()}.json`, { daily: [{ period: yISO, totalCost: 8, totalTokens: 100 }] });
  const out = runMerge(inputs);
  assert.deepStrictEqual(out.today, { period: todayISO, cost: 0, tokens: 0 });
  assert.strictEqual(out.degraded, true);
});

test('missing totalCost/totalTokens fields degrade to zero, no crash', () => {
  const inputs = goodInputs();
  inputs.daily = write(`md1-${Math.random()}.json`, { daily: [{ period: todayISO }] });
  const out = runMerge(inputs);
  assert.deepStrictEqual(out.today, { period: todayISO, cost: 0, tokens: 0 });
});

test('malformed month period degrades month', () => {
  const inputs = goodInputs();
  inputs.monthly = write(`mm-${Math.random()}.json`, { monthly: [{ period: 'December', totalCost: 9, totalTokens: 9 }] });
  const out = runMerge(inputs);
  assert.deepStrictEqual(out.month, { period: '', cost: 0, tokens: 0 });
  assert.strictEqual(out.degraded, true);
});

test('daily30 is sorted ascending by date', () => {
  const inputs = goodInputs();
  const d30 = write(`d30-${Math.random()}.json`, {
    daily: [
      { period: '2026-12-02', totalCost: 2, totalTokens: 300 },
      { period: '2026-11-28', totalCost: 1, totalTokens: 100 },
      { period: '2026-12-24', totalCost: 4, totalTokens: 400 },
    ],
  });
  const out = runMerge(inputs, d30);
  assert.deepStrictEqual(out.daily30.map((r) => r.date), ['2026-11-28', '2026-12-02', '2026-12-24']);
});

test('agents fall back to modelBreakdowns sums when totals absent', () => {
  const inputs = goodInputs();
  inputs.agents = write(`ma-${Math.random()}.json`, {
    monthly: [{ period: '2026-12', agents: [{ agent: 'X', modelBreakdowns: [{ cost: 1.5, inputTokens: 100, outputTokens: 50, cacheReadTokens: 10, cacheCreationTokens: 5 }] }] }],
  });
  const out = runMerge(inputs);
  assert.strictEqual(out.agents.length, 1);
  assert.strictEqual(out.agents[0].name, 'X');
  assert.strictEqual(out.agents[0].cost, 1.5);
  assert.strictEqual(out.agents[0].tokens, 165);
});

test('unparseable input file degrades instead of throwing', () => {
  const inputs = goodInputs();
  inputs.weekly = write('bad.json', '{ not json');
  const out = runMerge(inputs);
  assert.deepStrictEqual(out.week, { period: '', cost: 0, tokens: 0 });
  assert.strictEqual(out.degraded, true);
});
