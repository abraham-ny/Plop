# Releasing
1. Update `CHANGELOG`/commit messages. 2. `git tag v1.2.0 && git push --tags`.
The workflow tests, exports Windows + Linux, writes `SHA256SUMS.txt` and `version.json`, and creates the Release.
Point `manifest_url` in `data/online.json` at `https://github.com/<owner>/<repo>/releases/latest/download/version.json`.

## Secrets (never commit these)
Repository → Settings → Secrets → Actions. Needed only for signing/Android:
`ANDROID_KEYSTORE_B64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `WINDOWS_SIGN_CERT_B64`, `WINDOWS_SIGN_PASSWORD`.
Android: see docs/ANDROID.md (the APK job is best-effort; the release still publishes if it fails).
Unsigned Windows builds trigger SmartScreen warnings; the in-game updater verifies SHA-256 but is not a substitute for code signing.
