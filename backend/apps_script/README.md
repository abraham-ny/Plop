# Plop backend (Google Apps Script + Google Sheets)

## Deploy (about 10 minutes)
1. Create a Google Sheet (any name). **Extensions → Apps Script**. Replace the default file with `Code.gs`.
2. In the editor pick the function **`setup`** and press **Run**. Approve the permission prompt
   ("Advanced → Go to project (unsafe)" is normal for your own script). This creates and formats the
   `Players`, `Challenges`, `Scores`, `Telemetry`, `Progress`, `Attempts` and `Ops` sheets.
3. **Deploy → New deployment → type: Web app**. *Execute as*: **Me**. *Who has access*: **Anyone**. Deploy and
   copy the URL ending in `/exec`.
4. Smoke-test from a terminal (a JSON object with `"ok":true` and a `challenge` is the success case):
   `curl -L "<URL>?action=get_challenge&period=daily"`
5. Put the URL in `data/online.json` as `api_url`, commit, and run the game. Open **Daily challenge**.
   Check the `Challenges` sheet: exactly one row for today's date.

### Current deployment
The game ships pointing at this deployment (`data/online.json` → `api_url`):
`https://script.google.com/macros/s/AKfycbxsBuCMBnrv-OHH2iDBP30zMVFw1nqRECZWLrHt9EjZbIPLq17rP1tvY27imGu0VXyZ/exec`
Smoke test: `curl -L "https://script.google.com/macros/s/AKfycbxsBuCMBnrv-OHH2iDBP30zMVFw1nqRECZWLrHt9EjZbIPLq17rP1tvY27imGu0VXyZ/exec?action=get_challenge&period=daily"` should return `{"ok":true,"challenge":{...}}`.
If you ever create a *new* deployment (rather than a new version of this one) the URL changes and must be updated there.

### Updating the script later
Edit `Code.gs`, then **Deploy → Manage deployments → pencil icon → Version: New version → Deploy**. The `/exec`
URL stays the same. (Saving the editor alone does not change the live web app.)

### Tests
`node backend/apps_script/test/harness.js` runs `Code.gs` against in-memory mocks of the Google services
(registration, shared challenges, score validation, rate limiting, de-duplication, ranking, tie-breaks).
It does not prove Google's runtime behaves identically (quotas, latency, lock contention), so still do the smoke test.
`--dump-configs <file>` writes the server's published configs; the Godot suite validates every one of them.

## API (v1, POST body = JSON as text/plain)
`register`, `get_challenge{period}`, `start_attempt{challenge_id}`, `leaderboard{challenge_id,offset,limit}`,
`sync{ops[]}` (ops: `challenge_complete`, `level_complete`, `telemetry`, `progress`; de-duplicated by op id).

## Shared challenges
The server alone creates a challenge: UTC date key → deterministic seed (SHA-256 of `plop-v1|period|key`) →
configuration stored **once** under a unique `challenge_id` (guarded by `LockService`). Every client gets
the stored `configuration_json`, which the Godot generator (spec version 1) turns into the identical maze.
Existing rows are never regenerated, so changing the generator later cannot alter published challenges;
new generator versions bump `generator_version` and old clients keep reconstructing old ones.

## Trust model (honest limits)
* Per-player token issued at `register` (stored hashed). It identifies a install, it does not prove honesty.
* Scores must be inside the challenge window, above a minimum plausible time, rate-limited, de-duplicated.
* `start_attempt` gives the server a start timestamp: a claimed time longer than real elapsed time is rejected
  (`accepted`). Offline-started attempts are `unattested`.
* Clients can still be modified (replay a faster input stream, patch the timer). Apps Script cannot run the
  physics, so this is deterrence, not anti-cheat. Stronger validation needs server-side simulation or replays.
* Quotas: Apps Script has daily execution limits; fine for a small audience, not for a viral launch.
