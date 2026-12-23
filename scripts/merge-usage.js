#!/usr/bin/env node
// Merge ccusage JSON exports into the widget's usage.json snapshot (stdout).
// Usage: merge-usage.js <daily-last1> <weekly> <monthly> <monthly-by-agent> <daily-last7> [daily-last30]
const fs = require('fs');

const [dailyLast1Path, weeklyPath, monthlyPath, monthlyAgentPath, daily7Path, daily30Path] = process.argv.slice(2);
if (!dailyLast1Path || !weeklyPath || !monthlyPath || !monthlyAgentPath || !daily7Path) {
  console.error('usage: merge-usage.js <daily-last1> <weekly> <monthly> <monthly-by-agent> <daily-last7> [daily-last30]');
  process.exit(2);
}

const read = (p) => JSON.parse(fs.readFileSync(p, 'utf8'));
const num = (v) => (typeof v === 'number' && Number.isFinite(v) ? v : 0);

const periodRow = (json, key) => {
  const rows = json[key] || [];
  const r = rows[0];
  if (!r) throw new Error(`missing ${key}[0]`);
  return { period: String(r.period ?? ''), cost: num(r.totalCost), tokens: Math.round(num(r.totalTokens)) };
};

// Per-agent totals; fall back to summing model breakdowns if the top-level
// per-agent totals are absent in this ccusage version.
const agentList = (json) => {
  const row = (json.monthly || [])[0];
  if (!row) return [];
  const agents = row.agents || [];
  return agents
    .map((a) => {
      let cost = num(a.totalCost);
      let tokens = Math.round(num(a.totalTokens));
      if (!cost && Array.isArray(a.modelBreakdowns)) {
        cost = a.modelBreakdowns.reduce((s, m) => s + num(m.cost), 0);
        tokens = a.modelBreakdowns.reduce(
          (s, m) => s + Math.round(num(m.inputTokens) + num(m.outputTokens) + num(m.cacheReadTokens) + num(m.cacheCreationTokens)),
          0
        );
      }
      return { name: String(a.agent ?? 'unknown'), cost, tokens };
    })
    .sort((a, b) => b.cost - a.cost);
};

const out = {
  generatedAt: new Date().toISOString(),
  today: periodRow(read(dailyLast1Path), 'daily'),
  week: periodRow(read(weeklyPath), 'weekly'),
  month: periodRow(read(monthlyPath), 'monthly'),
  agents: agentList(read(monthlyAgentPath)),
  daily7: (read(daily7Path).daily || []).map((r) => ({
    date: String(r.period ?? ''),
    cost: num(r.totalCost),
    tokens: Math.round(num(r.totalTokens)),
  })),
};

// Optional 30-day series for the detail window (trend chart + table).
if (daily30Path && fs.existsSync(daily30Path)) {
  out.daily30 = (read(daily30Path).daily || [])
    .map((r) => ({
      date: String(r.period ?? ''),
      cost: num(r.totalCost),
      tokens: Math.round(num(r.totalTokens)),
    }))
    .sort((a, b) => a.date.localeCompare(b.date));
}

process.stdout.write(JSON.stringify(out) + '\n');
