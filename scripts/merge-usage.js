#!/usr/bin/env node
// Merge ccusage JSON exports into the widget's usage.json snapshot (stdout).
// Usage: merge-usage.js <daily-last1> <weekly> <monthly> <monthly-by-agent> <daily-last7> [daily-last30]
//
// Contract hardening (phase 1a):
// - period rows are validated instead of blindly taking rows[0]:
//   today must carry the local today's date; week/month must carry a
//   well-formed period identifier. Anything else degrades to a zero row.
// - Empty/missing/unparseable inputs never throw: the affected section
//   degrades to zero values and the snapshot gets "degraded": true so the
//   UI can tell the user the data is partial (Swift Codable ignores the
//   extra key, so existing snapshots stay decodable).
const fs = require('fs');

const [dailyLast1Path, weeklyPath, monthlyPath, monthlyAgentPath, daily7Path, daily30Path] = process.argv.slice(2);
if (!dailyLast1Path || !weeklyPath || !monthlyPath || !monthlyAgentPath || !daily7Path) {
  console.error('usage: merge-usage.js <daily-last1> <weekly> <monthly> <monthly-by-agent> <daily-last7> [daily-last30]');
  process.exit(2);
}

const num = (v) => (typeof v === 'number' && Number.isFinite(v) ? v : 0);

const safeRead = (p, label) => {
  try {
    return JSON.parse(fs.readFileSync(p, 'utf8'));
  } catch (e) {
    degraded = true;
    console.error(`warn: ${label}: unreadable input (${e.message.split('\n')[0]})`);
    return {};
  }
};

const pad = (n) => String(n).padStart(2, '0');
const todayLocalISO = () => {
  const d = new Date();
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
};
const isoDateRE = /^\d{4}-\d{2}-\d{2}$/;
const isoMonthRE = /^\d{4}-\d{2}$/;
const validCalendarDate = (s) => {
  if (!isoDateRE.test(s)) return false;
  const d = new Date(`${s}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === s;
};

let degraded = false;
const degrade = (why) => {
  degraded = true;
  console.error(`warn: ${why}`);
};

// First row of json[key], or null when absent/malformed. `valid` gates the
// period value; callers decide the zero-row fallback period.
const periodRow = (json, key, valid, zeroPeriod) => {
  const rows = (json && json[key]) || [];
  const r = rows[0];
  if (!r || r.period == null || String(r.period) === '') {
    degrade(`${key}: no row from upstream`);
    return { period: zeroPeriod, cost: 0, tokens: 0 };
  }
  const period = String(r.period);
  if (!valid(period)) {
    degrade(`${key}: unexpected period "${period}"`);
    return { period: zeroPeriod, cost: 0, tokens: 0 };
  }
  return { period, cost: num(r.totalCost), tokens: Math.round(num(r.totalTokens)) };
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

const dailySeries = (json, key) =>
  ((json && json[key]) || [])
    .map((r) => ({
      date: String(r.period ?? ''),
      cost: num(r.totalCost),
      tokens: Math.round(num(r.totalTokens)),
    }))
    .sort((a, b) => a.date.localeCompare(b.date));

const todayISO = todayLocalISO();
const out = {
  generatedAt: new Date().toISOString(),
  today: periodRow(safeRead(dailyLast1Path, 'daily-last1'), 'daily', (p) => p === todayISO, todayISO),
  week: periodRow(safeRead(weeklyPath, 'weekly'), 'weekly', validCalendarDate, ''),
  month: periodRow(safeRead(monthlyPath, 'monthly'), 'monthly', (p) => isoMonthRE.test(p), ''),
  agents: agentList(safeRead(monthlyAgentPath, 'monthly-by-agent')),
  daily7: dailySeries(safeRead(daily7Path, 'daily-last7'), 'daily'),
};

// Optional 30-day series for the detail window (trend chart + table).
if (daily30Path && fs.existsSync(daily30Path)) {
  out.daily30 = dailySeries(safeRead(daily30Path, 'daily-last30'), 'daily');
}

if (degraded) out.degraded = true;

process.stdout.write(JSON.stringify(out) + '\n');
