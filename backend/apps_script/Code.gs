/**
 * PLOP backend — Google Apps Script web app (API v1).
 * Storage: Google Sheets bound to this script. Deploy as Web app: execute as "Me", access "Anyone".
 * See README.md for setup and the trust model.
 *
 * Request  (POST, body text/plain JSON): {v:1, action, player_id, token, payload, client_version}
 * Response (JSON): {ok:true, ...} | {ok:false, error:"..."}
 */

var API_VERSION = 1;
var GENERATOR_VERSION = 1;
var ALGORITHMS = ['recursive_backtracker', 'randomized_prim', 'kruskal', 'recursive_division', 'growing_tree'];
var HEADERS = {
  Players: ['player_id', 'display_name', 'created_at', 'last_seen', 'profile_metadata', 'token_hash'],
  Challenges: ['challenge_id', 'challenge_date', 'period', 'generator_version', 'algorithm', 'seed', 'maze_type', 'configuration_json', 'created_at', 'expires_at'],
  Scores: ['submission_id', 'player_id', 'challenge_id', 'completion_time_ms', 'falls', 'submitted_at', 'validation_status'],
  Telemetry: ['event_id', 'player_id', 'event_type', 'event_timestamp', 'game_version', 'metadata_json'],
  Progress: ['player_id', 'progression_data', 'updated_at'],
  Attempts: ['attempt_token', 'player_id', 'challenge_id', 'started_at'],
  Ops: ['op_id', 'player_id', 'processed_at']
};
var MIN_SUBMIT_INTERVAL_MS = 3000;

function doPost(e) {
  try {
    var req = JSON.parse(e.postData.contents);
    return json_(route_(req));
  } catch (err) {
    return json_({ ok: false, error: 'bad_request' });
  }
}

function doGet(e) {
  // Public read-only endpoints (no auth): ?action=get_challenge&period=daily
  try {
    var p = e.parameter || {};
    if (p.action === 'get_challenge') return json_(getChallenge_({ period: p.period || 'daily' }));
    return json_({ ok: true, api_version: API_VERSION });
  } catch (err) {
    return json_({ ok: false, error: 'bad_request' });
  }
}

function json_(o) {
  return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON);
}

function route_(req) {
  if (req.v !== API_VERSION) return { ok: false, error: 'unsupported_version' };
  var a = req.action, p = req.payload || {};
  if (a === 'register') return register_(req, p);
  if (a === 'get_challenge') return getChallenge_(p);
  var player = authenticate_(req);
  if (!player) return { ok: false, error: 'unauthorized' };
  switch (a) {
    case 'start_attempt': return startAttempt_(player, p);
    case 'leaderboard': return leaderboard_(player, p);
    case 'sync': return sync_(player, p);
    default: return { ok: false, error: 'unknown_action' };
  }
}

// ---------------------------------------------------------------- sheets helpers
/** Run once from the Apps Script editor (Run -> setup) to create and format every sheet. */
function setup() {
  Object.keys(HEADERS).forEach(function (n) { sheet_(n); });
  return 'ok';
}
function sheet_(name) {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  var sh = ss.getSheetByName(name);
  if (!sh) {
    sh = ss.insertSheet(name);
    // Plain-text columns: stops Sheets from turning "2026-12-22" or ISO timestamps into Date objects,
    // which would change what clients read back. All numeric fields are converted with Number() on read.
    sh.getRange(1, 1, sh.getMaxRows(), HEADERS[name].length).setNumberFormat('@');
    sh.appendRow(HEADERS[name]);
  }
  return sh;
}
function rows_(name) {
  var sh = sheet_(name);
  var v = sh.getDataRange().getValues();
  var h = v[0], out = [];
  for (var i = 1; i < v.length; i++) {
    var o = {};
    for (var j = 0; j < h.length; j++) o[h[j]] = v[i][j];
    o._row = i + 1;
    out.push(o);
  }
  return out;
}
function append_(name, obj) {
  var h = HEADERS[name];
  sheet_(name).appendRow(h.map(function (k) { return obj[k] === undefined ? '' : obj[k]; }));
}
function hash_(s) {
  var d = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, s);
  return d.map(function (b) { return ('0' + (b & 0xff).toString(16)).slice(-2); }).join('');
}

// ---------------------------------------------------------------- players / auth
function register_(req, p) {
  var pid = String(req.player_id || '');
  if (!/^p_[0-9a-f]{16}$/.test(pid)) return { ok: false, error: 'bad_player_id' };
  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try {
    var existing = rows_('Players').filter(function (r) { return r.player_id === pid; });
    if (existing.length) return { ok: false, error: 'already_registered' };
    var token = Utilities.getUuid() + Utilities.getUuid();
    var name = String(p.display_name || 'Player').replace(/[^\w \-\.]/g, '').substring(0, 20) || 'Player';
    append_('Players', { player_id: pid, display_name: name, created_at: new Date().toISOString(), last_seen: new Date().toISOString(), profile_metadata: '{}', token_hash: hash_(token) });
    return { ok: true, token: token };
  } finally { lock.releaseLock(); }
}

function authenticate_(req) {
  if (!req.player_id || !req.token) return null;
  var cache = CacheService.getScriptCache();
  var key = 'auth_' + req.player_id;
  var th = cache.get(key);
  if (!th) {
    var r = rows_('Players').filter(function (x) { return x.player_id === req.player_id; })[0];
    if (!r) return null;
    th = r.token_hash;
    cache.put(key, th, 600);
  }
  return hash_(req.token) === th ? { player_id: req.player_id } : null;
}

// ---------------------------------------------------------------- challenges
/** Date-derived 32-bit seed so the canonical config is reproducible even if the sheet is lost. */
function seedFor_(period, key) {
  var h = hash_('plop-v1|' + period + '|' + key);
  return parseInt(h.substring(0, 8), 16) >>> 0;
}
function periodKey_(period, now) {
  var y = now.getUTCFullYear(), m = now.getUTCMonth() + 1, d = now.getUTCDate();
  var pad = function (n) { return (n < 10 ? '0' : '') + n; };
  if (period === 'monthly') return y + '-' + pad(m);
  if (period === 'weekly') {
    var t = new Date(Date.UTC(y, m - 1, d));
    var dow = (t.getUTCDay() + 6) % 7;            // Monday = 0
    t.setUTCDate(t.getUTCDate() - dow);
    return 'W' + t.getUTCFullYear() + '-' + pad(t.getUTCMonth() + 1) + '-' + pad(t.getUTCDate());
  }
  return y + '-' + pad(m) + '-' + pad(d);
}
function periodEnd_(period, now) {
  var y = now.getUTCFullYear(), m = now.getUTCMonth(), d = now.getUTCDate();
  if (period === 'monthly') return Date.UTC(y, m + 1, 1);
  if (period === 'weekly') { var dow = (now.getUTCDay() + 6) % 7; return Date.UTC(y, m, d - dow + 7); }
  return Date.UTC(y, m, d + 1);
}
function buildConfig_(period, key) {
  var seed = seedFor_(period, key);
  var level = period === 'daily' ? 25 : (period === 'weekly' ? 45 : 70);
  level += seed % 15;
  var t = 1 - Math.exp(-(level - 1) / 45);
  var lerp = function (a, b) { return a + (b - a) * t; };
  var algo = ALGORITHMS[seed % ALGORITHMS.length];
  var type = ((seed >>> 8) % 2 === 0) ? 'carved' : 'raised';
  var w = 5 + Math.round(t * 9), h = 5 + Math.round(t * 8);
  // Parameters are published verbatim; the client NEVER re-derives them.
  return {
    generator_version: GENERATOR_VERSION, seed: seed, algorithm: algo, maze_type: type,
    difficulty: level, width: w, height: h,
    parameters: {
      branching_factor: lerp(0.15, 0.85), dead_end_density: lerp(0.25, 0.75), turn_frequency: lerp(0.45, 0.9),
      corridor_width: lerp(0.9, 0.15), narrow_frequency: lerp(0, 0.7), hole_density: lerp(0.05, 0.55),
      route_length: lerp(0.4, 0.95), edge_proximity: lerp(0.1, 0.7), alternate_routes: lerp(0, 0.25), obstacle_density: 0
    },
    expected: { min_time_ms: Math.max(3000, (w + h) * 150) }
  };
}
function getChallenge_(p) {
  var period = ['daily', 'weekly', 'monthly'].indexOf(p.period) >= 0 ? p.period : 'daily';
  var now = new Date();
  var key = periodKey_(period, now);
  var id = period + '-' + key;
  var find = function () { return rows_('Challenges').filter(function (r) { return r.challenge_id === id; })[0]; };
  var found = find();             // fast path: no lock needed once the day's challenge exists
  if (!found) {
    var lock = LockService.getScriptLock();
    lock.waitLock(20000);
    try {
      found = find();             // re-check under the lock: another request may have created it
      if (!found) {
        var cfg = buildConfig_(period, key);
        var expires = periodEnd_(period, now);
        append_('Challenges', {
          challenge_id: id, challenge_date: key, period: period, generator_version: cfg.generator_version,
          algorithm: cfg.algorithm, seed: cfg.seed, maze_type: cfg.maze_type, configuration_json: JSON.stringify(cfg),
          created_at: now.toISOString(), expires_at: new Date(expires).toISOString()
        });
        found = find();
      }
    } finally { lock.releaseLock(); }
  }
  // Existing challenges are never regenerated: every client receives the stored configuration.
  return { ok: true, challenge: {
    challenge_id: String(found.challenge_id), challenge_date: String(found.challenge_date), period: String(found.period),
    configuration: JSON.parse(found.configuration_json), expires_at: String(found.expires_at),
    expires_at_unix: Math.floor(new Date(found.expires_at).getTime() / 1000)
  } };
}

// ---------------------------------------------------------------- attempts / scores
function startAttempt_(player, p) {
  var token = Utilities.getUuid();
  append_('Attempts', { attempt_token: token, player_id: player.player_id, challenge_id: String(p.challenge_id), started_at: Date.now() });
  return { ok: true, attempt_token: token, server_time: Date.now() };
}

function submitScore_(player, op) {
  var d = op.payload;
  var ch = rows_('Challenges').filter(function (r) { return r.challenge_id === d.challenge_id; })[0];
  if (!ch) return 'rejected';
  var cfg = JSON.parse(ch.configuration_json);
  var t = Number(d.time_ms), falls = Number(d.falls) || 0;
  if (!isFinite(t) || t < cfg.expected.min_time_ms || t > 6 * 3600 * 1000) return 'rejected';   // bounds
  var now = Date.now();
  // submission must be inside the challenge validity window (+1h grace for offline queueing)
  if (now > new Date(ch.expires_at).getTime() + 3600 * 1000) return 'rejected';
  var scores = rows_('Scores');
  var mine = scores.filter(function (s) { return s.player_id === player.player_id; });
  if (mine.some(function (s) { return s.submission_id === d.submission_id; })) return 'done';  // duplicate id
  var recent = mine.filter(function (s) { return now - new Date(s.submitted_at).getTime() < MIN_SUBMIT_INTERVAL_MS; });
  if (recent.length) return 'retry';                                                          // rate limit
  var status = 'unattested';
  if (d.attempt_token) {
    var at = rows_('Attempts').filter(function (a) { return a.attempt_token === d.attempt_token && a.player_id === player.player_id && a.challenge_id === d.challenge_id; })[0];
    if (at) {
      var elapsed = now - Number(at.started_at);
      // The claimed time cannot exceed real elapsed time since the server issued the attempt.
      status = (t <= elapsed + 2000) ? 'accepted' : 'rejected';
    }
  }
  if (status === 'rejected') return 'rejected';
  append_('Scores', { submission_id: d.submission_id, player_id: player.player_id, challenge_id: d.challenge_id, completion_time_ms: Math.round(t), falls: falls, submitted_at: new Date(now).toISOString(), validation_status: status });
  return 'done';
}

function leaderboard_(player, p) {
  var limit = Math.min(100, Math.max(1, Number(p.limit) || 25)), offset = Math.max(0, Number(p.offset) || 0);
  var players = {};
  rows_('Players').forEach(function (r) { players[r.player_id] = r.display_name; });
  // best valid time per player; sort by time ascending, ties -> earliest submission
  var best = {};
  rows_('Scores').filter(function (s) { return s.challenge_id === p.challenge_id && (s.validation_status === 'accepted' || s.validation_status === 'unattested'); })
    .forEach(function (s) {
      var cur = best[s.player_id], t = Number(s.completion_time_ms);
      var sub = new Date(s.submitted_at).getTime();
      if (!cur || t < cur.t || (t === cur.t && sub < cur.sub)) best[s.player_id] = { t: t, falls: Number(s.falls), sub: sub, pid: s.player_id, st: s.validation_status };
    });
  var list = Object.keys(best).map(function (k) { return best[k]; }).sort(function (a, b) { return a.t - b.t || a.sub - b.sub; });
  var entries = list.slice(offset, offset + limit).map(function (e, i) {
    return { rank: offset + i + 1, display_name: players[e.pid] || 'Player', time_ms: e.t, falls: e.falls, submitted_at: new Date(e.sub).toISOString() };
  });
  var me = null;
  list.forEach(function (e, i) { if (e.pid === player.player_id) me = { rank: i + 1, time_ms: e.t, falls: e.falls }; });
  return { ok: true, entries: entries, total: list.length, player_rank: me };
}

// ---------------------------------------------------------------- outbox sync
function sync_(player, p) {
  var ops = (p.ops || []).slice(0, 50);
  var seen = {};
  rows_('Ops').filter(function (r) { return r.player_id === player.player_id; }).forEach(function (r) { seen[r.op_id] = true; });
  var done = [], rejected = [];
  ops.forEach(function (op) {
    if (seen[op.id]) { done.push(op.id); return; }                  // de-duplicate by op id
    var res = 'done';
    try {
      if (op.type === 'challenge_complete') res = submitScore_(player, op);
      else if (op.type === 'telemetry') append_('Telemetry', { event_id: op.id, player_id: player.player_id, event_type: String(op.payload.event || 'event'), event_timestamp: new Date().toISOString(), game_version: String(op.payload.game_version || ''), metadata_json: JSON.stringify(op.payload).substring(0, 2000) });
      else if (op.type === 'progress') {
        var sh = sheet_('Progress'), rs = rows_('Progress').filter(function (r) { return r.player_id === player.player_id; })[0];
        var data = JSON.stringify(op.payload).substring(0, 40000);
        if (rs) sh.getRange(rs._row, 1, 1, 3).setValues([[player.player_id, data, new Date().toISOString()]]);
        else append_('Progress', { player_id: player.player_id, progression_data: data, updated_at: new Date().toISOString() });
      }
      // level_complete is stored as telemetry-style progress info only
      else if (op.type === 'level_complete') append_('Telemetry', { event_id: op.id, player_id: player.player_id, event_type: 'level_complete', event_timestamp: new Date().toISOString(), game_version: '', metadata_json: JSON.stringify(op.payload) });
    } catch (err) { res = 'retry'; }
    if (res === 'done') { append_('Ops', { op_id: op.id, player_id: player.player_id, processed_at: new Date().toISOString() }); done.push(op.id); }
    else if (res === 'rejected') { append_('Ops', { op_id: op.id, player_id: player.player_id, processed_at: new Date().toISOString() }); done.push(op.id); } // permanent: drop so it is not retried forever
    // 'retry' -> left out of `done`; client keeps it and backs off
  });
  return { ok: true, done: done, rejected: [] };
}
