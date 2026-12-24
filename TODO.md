# TODO
1. Playtest feel on a real display/mouse: board weight, marble friction/damping, camera framing, hint text overlap.
2. Visual review of all marble presets and every wood finish; tune fresnel/refraction; Forward+ evaluation (SSAO, TAA).
3. Listen to and tune audio; add recorded wood samples to `resources/audio/<id>.wav` (auto-preferred over synthesis).
4. Deploy `backend/apps_script`, set `data/online.json`, test two clients receive the identical daily maze, submit/rank.
5. Run the release workflow on a test tag (desktop + android jobs); verify the Windows updater script; add the Android keystore secrets for release signing; AAB/Gradle build for the Play Store.
5b. Test the Android build on a real phone: sensor axis directions (tilt schemes), performance, notch insets, Back button.
6. Telemetry events + progress sync ops (backend supports them; client only emits level/challenge completion).
7. Weekly/monthly UI, rewarded-ad revive (needs an ad SDK), obstacle generator, replay UI (recording exists in Gameplay).
8. Automated visual/regression tests, gamepad/touch/accelerometer hardware tests, accessibility pass, localisation.
