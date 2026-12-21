# Plop backend (Google Apps Script + Google Sheets)

## Deploy
1. Create a Google Sheet (any name). Extensions → Apps Script. Paste `Code.gs`.
2. Run any function once (e.g. `doGet`) and grant permissions. Sheets (`Players`, `Challenges`, `Scores`,
   `Telemetry`, `Progress`, `Attempts`, `Ops`) are created on first use.
3. Deploy → New deployment → Web app. Execute as **Me**, access **Anyone**. Copy the `/exec` URL.
4. Put the URL in `data/online.json` (`api_url`). No secret is stored in the client.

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
