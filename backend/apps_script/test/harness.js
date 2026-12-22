// Runs Code.gs in Node with in-memory mocks of SpreadsheetApp/LockService/CacheService/Utilities.
// usage: node harness.js [--dump-configs ../../../tests/fixtures/server_configs.json]
const vm = require('vm'), fs = require('fs'), crypto = require('crypto'), path = require('path');
let clock = Date.UTC(2026, 11, 22, 10, 0, 0);
class FakeDate extends Date {
  constructor(...a) { if (a.length === 0) super(clock); else super(...a); }
  static now() { return clock; }
}
const sheets = {};
function mkSheet(name) {
  const s = { name, rows: [], textCols: 0 };
  const conv = (v) => (s.textCols ? String(v) : (typeof v === 'string' && /^\d{4}-\d{2}-\d{2}/.test(v) ? new FakeDate(v) : v));
  s.getMaxRows = () => 1000;
  s.getRange = (r, c, nr, nc) => ({
    setNumberFormat: () => { s.textCols = nc; },
    setValues: (vals) => { vals.forEach((row, i) => row.forEach((v, j) => { s.rows[r - 1 + i][c - 1 + j] = conv(v); })); },
  });
  s.appendRow = (row) => { s.rows.push(row.map((v, i) => (s.rows.length === 0 ? v : conv(v)))); };
  s.getDataRange = () => ({ getValues: () => s.rows.map((r) => r.slice()) });
  return s;
}
const ctx = {
  console, Date: FakeDate, JSON, Math, Object, Array, String, Number, isFinite, parseInt, RegExp,
  SpreadsheetApp: { getActiveSpreadsheet: () => ({ getSheetByName: (n) => sheets[n] || null, insertSheet: (n) => (sheets[n] = mkSheet(n)) }) },
  LockService: { getScriptLock: () => ({ waitLock() {}, releaseLock() {} }) },
  CacheService: (() => { const m = {}; return { getScriptCache: () => ({ get: (k) => m[k] || null, put: (k, v) => { m[k] = v; } }) }; })(),
  Utilities: {
    DigestAlgorithm: { SHA_256: 'sha256' },
    computeDigest: (alg, s) => Array.from(crypto.createHash('sha256').update(s).digest()).map((b) => (b > 127 ? b - 256 : b)),
    getUuid: () => crypto.randomUUID(),
  },
  ContentService: { MimeType: { JSON: 'json' }, createTextOutput: (s) => ({ content: s, setMimeType() { return this; } }) },
};
vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(__dirname, '..', 'Code.gs'), 'utf8'), ctx);

let pass = 0, fail = 0;
const ok = (c, m) => { if (c) pass++; else { fail++; console.error('  FAIL', m); } };
const call = (req) => JSON.parse(ctx.doPost({ postData: { contents: JSON.stringify(Object.assign({ v: 1 }, req)) } }).content);
const pid = () => 'p_' + crypto.randomBytes(8).toString('hex');
const adv = (ms) => { clock += ms; };

// --- registration / auth
const A = { id: pid() }, B = { id: pid() }, C = { id: pid() }, D = { id: pid() }, E = { id: pid() };
for (const p of [A, B, C, D, E]) {
  const r = call({ action: 'register', player_id: p.id, payload: { display_name: 'Player ' + p.id.slice(2, 5) } });
  ok(r.ok && r.token, 'register'); p.token = r.token;
}
ok(call({ action: 'register', player_id: A.id, payload: {} }).error === 'already_registered', 'duplicate register rejected');
ok(call({ action: 'register', player_id: 'bad', payload: {} }).error === 'bad_player_id', 'bad id rejected');
const authed = (p, action, payload) => call({ action, player_id: p.id, token: p.token, payload });
ok(call({ action: 'leaderboard', player_id: A.id, token: 'nope', payload: {} }).error === 'unauthorized', 'wrong token rejected');

// --- shared challenge: identical for everyone, stable all day, new tomorrow
const c1 = call({ action: 'get_challenge', payload: { period: 'daily' } });
adv(6 * 3600 * 1000);
const c2 = call({ action: 'get_challenge', payload: { period: 'daily' } });
ok(c1.ok && JSON.stringify(c1) === JSON.stringify(c2), 'daily challenge identical on every request');
ok(c1.challenge.challenge_id === 'daily-2026-12-22' && c1.challenge.challenge_date === '2026-12-22', 'challenge id/date are plain strings (text columns)');
ok(Object.keys(sheets.Challenges.rows).length === 2, 'exactly one Challenges row created');
ok(c1.challenge.configuration.generator_version === 1, 'generator version published');
ok(call({ action: 'get_challenge', payload: { period: 'weekly' } }).challenge.challenge_id.startsWith('weekly-W'), 'weekly challenge');
ok(call({ action: 'get_challenge', payload: { period: 'monthly' } }).challenge.challenge_id === 'monthly-2026-12', 'monthly challenge');
const chId = c1.challenge.challenge_id, minMs = c1.challenge.configuration.expected.min_time_ms;

// --- attempts and score validation
const submit = (p, time, extra) => authed(p, 'sync', { ops: [{ id: 'op_' + crypto.randomBytes(5).toString('hex'), type: 'challenge_complete',
  payload: Object.assign({ challenge_id: chId, time_ms: time, falls: 1, submission_id: 's_' + crypto.randomBytes(5).toString('hex') }, extra) }] });
const att = (p) => authed(p, 'start_attempt', { challenge_id: chId }).attempt_token;
const scores = () => sheets.Scores ? sheets.Scores.rows.length - 1 : 0;

let tokA = att(A); adv(40000);
let r = submit(A, 1000, { attempt_token: tokA });
ok(r.done.length === 1 && scores() === 0, 'implausibly fast time rejected (op dropped, no score)');
tokA = att(A); adv(30000);
r = submit(A, 120000, { attempt_token: tokA });
ok(scores() === 0, 'claimed time longer than real elapsed time rejected');
tokA = att(A); adv(30000);
r = submit(A, 28000, { attempt_token: tokA });
ok(scores() === 1 && sheets.Scores.rows[1][6] === 'accepted', 'attested legit time accepted');
const dupPayload = { id: 'op_dup', type: 'challenge_complete', payload: { challenge_id: chId, time_ms: 25000, falls: 0, submission_id: 's_dup', attempt_token: '' } };
adv(5000);
authed(A, 'sync', { ops: [dupPayload] }); const n1 = scores();
authed(A, 'sync', { ops: [dupPayload] });
ok(scores() === n1, 'same op id twice => stored once (dedupe)');
adv(5000);
const sameSub = (opid) => ({ id: opid, type: 'challenge_complete', payload: { challenge_id: chId, time_ms: 27000, falls: 0, submission_id: 's_same', attempt_token: '' } });
authed(A, 'sync', { ops: [sameSub('op_x1')] }); const n2 = scores(); adv(5000);
authed(A, 'sync', { ops: [sameSub('op_x2')] });
ok(scores() === n2, 'same submission_id under a new op id is not stored twice');
// rate limit: back-to-back score from the same player is deferred (kept client-side), not lost
r = submit(A, 24000, {}); const r2 = submit(A, 23000, {});
ok(r2.done.length === 0, 'rapid second submission deferred with retry');
// unattested (started offline) is ranked but flagged
adv(10000); submit(B, 26000, {}); adv(4000); submit(C, 26000, {});  // tie with B, C later
adv(4000);
const tB = att(B); adv(40000); submit(B, 36000, { attempt_token: tB });   // B's slower 2nd run must not replace best
adv(4000); submit(D, 50000, {}); adv(4000); submit(E, 29000, {}); adv(4000); submit(D, 29000, {});   // D improves to tie E later
const lb0 = authed(C, 'leaderboard', { challenge_id: chId, offset: 0, limit: 20 }).entries;
const nm = (p) => 'Player ' + p.id.slice(2, 5);
ok(lb0.findIndex((e) => e.display_name === nm(E)) < lb0.findIndex((e) => e.display_name === nm(D)), 'equal times: whoever reached it first ranks higher');
const lb = authed(C, 'leaderboard', { challenge_id: chId, offset: 0, limit: 10 });
const times = lb.entries.map((e) => e.time_ms);
ok(lb.ok && times.every((t, i) => i === 0 || t >= times[i - 1]), 'leaderboard sorted by time ascending');
ok(lb.entries.filter((e) => e.display_name === 'Player ' + B.id.slice(2, 5)).length === 1, 'one entry per player (best time)');
const iB = lb.entries.findIndex((e) => e.display_name.endsWith(B.id.slice(2, 5))), iC = lb.entries.findIndex((e) => e.display_name.endsWith(C.id.slice(2, 5)));
ok(iB >= 0 && iC >= 0 && iB < iC, 'tie broken by earliest valid submission');
ok(lb.player_rank && lb.player_rank.rank === iC + 1, 'player rank reported');
ok(lb.entries[0].rank === 1 && typeof lb.entries[0].falls === 'number', 'rank and falls present');
const page = authed(C, 'leaderboard', { challenge_id: chId, offset: 1, limit: 1 });
ok(page.entries.length === 1 && page.entries[0].rank === 2 && page.total === lb.total, 'pagination');

// --- telemetry + dedupe
const tel = { id: 'op_t1', type: 'telemetry', payload: { event: 'level_start', game_version: '0.1.0' } };
authed(A, 'sync', { ops: [tel] }); authed(A, 'sync', { ops: [tel] });
ok(sheets.Telemetry.rows.length - 1 === 1, 'telemetry de-duplicated by op id');

// --- next day: new challenge, old one untouched
adv(24 * 3600 * 1000);
const c3 = call({ action: 'get_challenge', payload: { period: 'daily' } });
ok(c3.challenge.challenge_id === 'daily-2026-12-23' && c3.challenge.configuration.seed !== c1.challenge.configuration.seed, 'new day => new challenge');

console.log(`backend harness: ${pass} passed, ${fail} failed`);

// optional: dump 60 days of server configs so the Godot tests can validate that the client generates them
const di = process.argv.indexOf('--dump-configs');
if (di > 0) {
  const out = [];
  for (let d = 0; d < 60; d++) {
    clock = Date.UTC(2027, 0, 1 + d, 12);
    for (const period of ['daily', 'weekly', 'monthly']) {
      const c = call({ action: 'get_challenge', payload: { period } }).challenge;
      out.push({ id: c.challenge_id, configuration: c.configuration });
    }
  }
  fs.mkdirSync(path.dirname(process.argv[di + 1]), { recursive: true });
  fs.writeFileSync(process.argv[di + 1], JSON.stringify(out));
  console.log('dumped', out.length, 'configs');
}
process.exit(fail ? 1 : 0);
