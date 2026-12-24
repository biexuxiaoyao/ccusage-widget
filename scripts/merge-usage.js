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

// --- derive mode (phase 4b): weekly/monthly/today/daily7 derived from one
// `ccusage daily --last 91` export instead of four separate CLI calls. The
// flag name keeps the historical "daily30" spelling; the daily-range export
// now carries up to 91 rows so the detail window's 7/30/90-day range
// selector is fully covered (the 91 also keeps 31-day-month coverage).
// Usage: merge-usage.js --derive-from-daily30 <daily-range> <monthly-by-agent> [--now YYYY-MM-DD]
// The legacy 6-input mode below is untouched; `--now` is a test hook that
// pins "today" to a local calendar date (boundary tests for month/year edges).
const CLI_ARGS = process.argv.slice(2);
if (CLI_ARGS[0] === '--derive-from-daily30') {
  const daily30Path = CLI_ARGS[1];
  const agentPath = CLI_ARGS[2];
  const nowIdx = CLI_ARGS.indexOf('--now');
  const nowArg = nowIdx !== -1 ? CLI_ARGS[nowIdx + 1] : null;
  if (!daily30Path || !agentPath) {
    console.error('usage: merge-usage.js --derive-from-daily30 <daily-range> <monthly-by-agent> [--now YYYY-MM-DD]');
    process.exit(2);
  }
  runDeriveFromDaily30(daily30Path, agentPath, nowArg);
  process.exit(0);
}

function runDeriveFromDaily30(daily30Path, agentPath, nowArg) {
  let degraded = false;
  const degrade = (why) => {
    degraded = true;
    console.error(`warn: ${why}`);
  };
  const num = (v) => (typeof v === 'number' && Number.isFinite(v) ? v : 0);
  const pad = (n) => String(n).padStart(2, '0');
  const localISO = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;

  // Pin "now" when --now is given (local calendar date, midnight-local).
  let now = new Date();
  if (nowArg) {
    const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(nowArg));
    if (!m) {
      console.error(`warn: --now "${nowArg}" not YYYY-MM-DD, using current date`);
    } else {
      now = new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
    }
  }
  const todayISO = localISO(now);

  // Read the single daily-range export. Unreadable/malformed => zero rows
  // everywhere and degraded (mirrors the legacy per-section degradation).
  let dailyRows = null;
  try {
    const j = JSON.parse(fs.readFileSync(daily30Path, 'utf8'));
    dailyRows = ((j && j.daily) || [])
      .map((r) => ({ date: String(r.period ?? ''), cost: num(r.totalCost), tokens: Math.round(num(r.totalTokens)) }))
      .filter((r) => /^\d{4}-\d{2}-\d{2}$/.test(r.date))
      .sort((a, b) => a.date.localeCompare(b.date));
  } catch (e) {
    degrade(`daily-range: unreadable input (${e.message.split('\n')[0]})`);
  }
  const rows = dailyRows || [];

  // Local week starts Monday (matches `ccusage weekly` period, verified).
  const dow = (now.getDay() + 6) % 7; // 0 = Monday
  const monday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - dow);
  const mondayISO = localISO(monday);
  const monthStartISO = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-01`;
  const week7ago = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 6);
  const week7agoISO = localISO(week7ago);

  // Period section from a date-range sum. Empty range => zero row with the
  // legacy fallback period ('' for week/month, todayISO for today) + degraded,
  // exactly mirroring the legacy mode's empty-input behaviour.
  const sumRange = (fromISO, toISO) => {
    const sel = rows.filter((r) => r.date >= fromISO && r.date <= toISO);
    return {
      count: sel.length,
      cost: sel.reduce((s, r) => s + r.cost, 0),
      tokens: sel.reduce((s, r) => s + r.tokens, 0),
    };
  };

  const todaySum = sumRange(todayISO, todayISO);
  const today = todaySum.count > 0
    ? { period: todayISO, cost: todaySum.cost, tokens: todaySum.tokens }
    : (degrade('today: no row in daily-range'), { period: todayISO, cost: 0, tokens: 0 });

  const weekSum = sumRange(mondayISO, todayISO);
  const week = weekSum.count > 0
    ? { period: mondayISO, cost: weekSum.cost, tokens: weekSum.tokens }
    : (degrade('week: no rows in daily-range'), { period: '', cost: 0, tokens: 0 });

  const monthSum = sumRange(monthStartISO, todayISO);
  const month = monthSum.count > 0
    ? { period: monthStartISO.slice(0, 7), cost: monthSum.cost, tokens: monthSum.tokens }
    : (degrade('month: no rows in daily-range'), { period: '', cost: 0, tokens: 0 });

  // Agents: same extraction/sorting as the legacy mode (duplicated here so
  // the legacy code path stays byte-identical).
  let agentJson = {};
  try {
    agentJson = JSON.parse(fs.readFileSync(agentPath, 'utf8'));
  } catch (e) {
    degrade(`monthly-by-agent: unreadable input (${e.message.split('\n')[0]})`);
  }
  const agentRow = (agentJson.monthly || [])[0];
  const agents = (agentRow && agentRow.agents ? agentRow.agents : [])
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

  const daily7 = rows.filter((r) => r.date >= week7agoISO && r.date <= todayISO);

  const out = {
    generatedAt: new Date().toISOString(),
    today,
    week,
    month,
    agents,
    daily7,
  };
  // daily30 passthrough (up to 91 entries with --last 91): only when the
  // export was readable, so Swift's daily30 ?? daily7 fallback still works
  // on a broken export (same contract as the legacy optional key). The
  // detail window filters the passthrough to its 7/30/90-day range.
  if (dailyRows) out.daily30 = rows;
  if (degraded) out.degraded = true;

  process.stdout.write(JSON.stringify(out) + '\n');
}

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
