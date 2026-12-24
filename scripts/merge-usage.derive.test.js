'use strict';
// Contract tests for merge-usage.js derive mode (phase 4b):
// today/week/month/daily7/daily30 derived from one daily-range export.
// Run: node --test scripts/
const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const MERGE = path.join(__dirname, 'merge-usage.js');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'merge-usage-derive-'));

const write = (name, obj) => {
  const p = path.join(tmp, name);
  fs.writeFileSync(p, typeof obj === 'string' ? obj : JSON.stringify(obj));
  return p;
};

// Build a `ccusage daily --json` shaped export from [date, cost, tokens] rows.
const dailyExport = (rows) => ({
  daily: rows.map(([period, totalCost, totalTokens]) => ({ period, totalCost, totalTokens })),
});

let n = 0;
// Run derive mode; `now` pins the local "today" via the --now test hook.
const runDerive = (rows, agentJson, now, rawDaily30) => {
  const d30 = rawDaily30 !== undefined ? rawDaily30 : write(`d30-${n++}.json`, dailyExport(rows));
  const ag = write(`ag-${n++}.json`, agentJson || { monthly: [] });
  const args = ['--derive-from-daily30', d30, ag];
  if (now) args.push('--now', now);
  const stdout = execFileSync('node', [MERGE, ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  return JSON.parse(stdout);
};

const AGENTS = {
  monthly: [{
    period: '2026-12',
    agents: [
      { agent: 'B', totalCost: 40, totalTokens: 8000 },
      { agent: 'A', totalCost: 60, totalTokens: 12000 },
    ],
  }],
};

test('derive: today/week/month/daily7/daily30/agents all derived correctly', () => {
  const out = runDerive([
    ['2026-12-20', 1, 100],   // before this week, inside daily7? no: 12-20 is 4 days before 12-24 -> inside last-7 window? today-6 = 12-18, so yes inside
    ['2026-12-21', 10, 1000], // Monday
    ['2026-12-22', 20, 2000],
    ['2026-12-23', 5.5, 500],
    ['2026-12-24', 2.25, 250], // today (Thursday)
  ], AGENTS, '2026-12-24');
  assert.deepStrictEqual(out.today, { period: '2026-12-24', cost: 2.25, tokens: 250 });
  assert.deepStrictEqual(out.week, { period: '2026-12-21', cost: 37.75, tokens: 3750 });
  assert.deepStrictEqual(out.month, { period: '2026-12', cost: 38.75, tokens: 3850 });
  assert.deepStrictEqual(out.daily7.map((r) => r.date), ['2026-12-20', '2026-12-21', '2026-12-22', '2026-12-23', '2026-12-24']);
  assert.strictEqual(out.daily30.length, 5);
  assert.deepStrictEqual(out.agents.map((a) => a.name), ['A', 'B']);
  assert.strictEqual(out.degraded, undefined);
});

test('derive: week starting on Monday contains only today when now is Monday', () => {
  const out = runDerive([
    ['2026-12-20', 9, 900], // previous week -> excluded from week, kept in month
    ['2026-12-21', 3, 300], // today is Monday 2026-12-21
  ], AGENTS, '2026-12-21');
  assert.deepStrictEqual(out.week, { period: '2026-12-21', cost: 3, tokens: 300 });
  assert.deepStrictEqual(out.month, { period: '2026-12', cost: 12, tokens: 1200 });
  assert.strictEqual(out.degraded, undefined);
});

test('derive: month boundary excludes previous-month rows (today = 2nd)', () => {
  const out = runDerive([
    ['2026-11-29', 100, 10000], // previous month (Sunday)
    ['2026-11-30', 7, 700],     // previous month (Monday of this week!)
    ['2026-12-01', 2, 200],
    ['2026-12-02', 1, 100],     // today (Wednesday)
  ], AGENTS, '2026-12-02');
  // Week = Monday 2026-11-30 .. today: spans the month boundary.
  assert.deepStrictEqual(out.week, { period: '2026-11-30', cost: 10, tokens: 1000 });
  // Month = 2026-12-01 .. today: only December rows.
  assert.deepStrictEqual(out.month, { period: '2026-12', cost: 3, tokens: 300 });
  assert.strictEqual(out.degraded, undefined);
});

test('derive: year boundary — Mon 2026-12-28 week, Jan month, today Jan 1', () => {
  const out = runDerive([
    ['2026-12-27', 50, 5000], // previous year + previous week -> excluded from week/month, but inside daily7 (today-6 = 12-26)
    ['2026-12-28', 4, 400],   // Monday of this week (2026)
    ['2026-12-29', 5, 500],
    ['2026-12-30', 6, 600],
    ['2026-12-31', 7, 700],
    ['2027-01-01', 1, 100],   // today (Friday)
  ], AGENTS, '2027-01-01');
  assert.deepStrictEqual(out.today, { period: '2027-01-01', cost: 1, tokens: 100 });
  assert.deepStrictEqual(out.week, { period: '2026-12-28', cost: 23, tokens: 2300 });
  assert.deepStrictEqual(out.month, { period: '2027-01', cost: 1, tokens: 100 });
  assert.deepStrictEqual(out.daily7.map((r) => r.date), ['2026-12-27', '2026-12-28', '2026-12-29', '2026-12-30', '2026-12-31', '2027-01-01']);
  assert.strictEqual(out.degraded, undefined);
});

test('derive: month-end coverage — all 31 days of a 31-day month sum into month', () => {
  const rows = [];
  for (let day = 1; day <= 31; day++) rows.push([`2026-12-${String(day).padStart(2, '0')}`, 1, 10]);
  const out = runDerive(rows, AGENTS, '2026-12-31');
  assert.deepStrictEqual(out.month, { period: '2026-12', cost: 31, tokens: 310 });
  assert.strictEqual(out.daily30.length, 31);
  assert.strictEqual(out.degraded, undefined);
});

test('derive: 91-day export passes through in full (detail 90-day range covered)', () => {
  // `ccusage daily --last 91` shaped export: 91 consecutive days ending on
  // the pinned "today". daily30 must keep all 91 rows (the detail window's
  // 7/30/90-day selector filters them), while today/week/month semantics
  // stay anchored on the 31-day-month window as before.
  const rows = [];
  const end = new Date(2026, 11, 24); // 2026-12-24
  for (let i = 90; i >= 0; i--) {
    const d = new Date(end.getFullYear(), end.getMonth(), end.getDate() - i);
    const iso = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
    rows.push([iso, 1, 10]);
  }
  const out = runDerive(rows, AGENTS, '2026-12-24');
  assert.strictEqual(rows[0][0], '2026-09-25'); // 91 days back from 2026-12-24
  assert.strictEqual(out.daily30.length, 91);
  assert.strictEqual(out.daily30[0].date, '2026-09-25');
  assert.strictEqual(out.daily30[90].date, '2026-12-24');
  // Month/week still derive from the local month/week windows only.
  assert.deepStrictEqual(out.month, { period: '2026-12', cost: 24, tokens: 240 });
  assert.deepStrictEqual(out.week, { period: '2026-12-21', cost: 4, tokens: 40 });
  assert.deepStrictEqual(out.today, { period: '2026-12-24', cost: 1, tokens: 10 });
  assert.strictEqual(out.degraded, undefined);
});

test('derive: missing today row degrades today to zero, legacy fallback period', () => {
  const out = runDerive([
    ['2026-12-22', 10, 1000],
    ['2026-12-23', 5, 500],
  ], AGENTS, '2026-12-24'); // no row for today
  assert.deepStrictEqual(out.today, { period: '2026-12-24', cost: 0, tokens: 0 });
  assert.strictEqual(out.degraded, true);
  // week/month still derive from the available rows
  assert.deepStrictEqual(out.week, { period: '2026-12-21', cost: 15, tokens: 1500 });
});

test('derive: empty week range degrades week with empty fallback period', () => {
  // today 2026-12-24 (Thu), Monday = 12-21; only rows before Monday.
  const out = runDerive([
    ['2026-12-19', 8, 800],
    ['2026-12-20', 2, 200],
  ], AGENTS, '2026-12-24');
  assert.deepStrictEqual(out.week, { period: '', cost: 0, tokens: 0 });
  assert.strictEqual(out.degraded, true);
  assert.deepStrictEqual(out.month, { period: '2026-12', cost: 10, tokens: 1000 });
});

test('derive: unreadable daily-range degrades everything, daily30 key omitted', () => {
  const bad = write('bad.json', '{ not json');
  const out = runDerive([], AGENTS, '2026-12-24', bad);
  assert.deepStrictEqual(out.today, { period: '2026-12-24', cost: 0, tokens: 0 });
  assert.deepStrictEqual(out.week, { period: '', cost: 0, tokens: 0 });
  assert.deepStrictEqual(out.month, { period: '', cost: 0, tokens: 0 });
  assert.deepStrictEqual(out.daily7, []);
  assert.strictEqual(out.daily30, undefined);
  assert.strictEqual(out.degraded, true);
  assert.deepStrictEqual(out.agents.map((a) => a.name), ['A', 'B']); // agents still work
});

test('derive: daily7 window is exactly [today-6, today], gaps simply absent', () => {
  const out = runDerive([
    ['2026-12-17', 1, 100],  // today-7 -> outside daily7
    ['2026-12-18', 2, 200],  // today-6 -> first daily7 day
    ['2026-12-21', 3, 300],  // 19/20 have no usage -> absent from daily7
    ['2026-12-24', 4, 400],
  ], AGENTS, '2026-12-24');
  assert.deepStrictEqual(out.daily7.map((r) => r.date), ['2026-12-18', '2026-12-21', '2026-12-24']);
});

test('derive: per-row token rounding matches legacy dailySeries semantics', () => {
  const out = runDerive([
    ['2026-12-23', 1, 10.4], // rounds to 10
    ['2026-12-24', 1, 10.6], // rounds to 11
  ], AGENTS, '2026-12-24');
  assert.deepStrictEqual(out.week, { period: '2026-12-21', cost: 2, tokens: 21 });
});

test('derive: agents fall back to modelBreakdowns sums when totals absent', () => {
  const ag = {
    monthly: [{ period: '2026-12', agents: [{ agent: 'X', modelBreakdowns: [{ cost: 1.5, inputTokens: 100, outputTokens: 50, cacheReadTokens: 10, cacheCreationTokens: 5 }] }] }],
  };
  const out = runDerive([['2026-12-24', 1, 100]], ag, '2026-12-24');
  assert.strictEqual(out.agents.length, 1);
  assert.strictEqual(out.agents[0].name, 'X');
  assert.strictEqual(out.agents[0].cost, 1.5);
  assert.strictEqual(out.agents[0].tokens, 165);
});

test('derive: invalid --now falls back to current date with a warning, no crash', () => {
  const d30 = write(`d30-now-${n++}.json`, dailyExport([['2026-12-24', 1, 100]]));
  const ag = write(`ag-now-${n++}.json`, { monthly: [] });
  const stdout = execFileSync(
    'node',
    [MERGE, '--derive-from-daily30', d30, ag, '--now', 'December'],
    { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }
  );
  const out = JSON.parse(stdout);
  assert.match(out.today.period, /^\d{4}-\d{2}-\d{2}$/);
});
