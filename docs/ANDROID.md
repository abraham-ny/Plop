# Plop on Android

## Controls (Settings → Controls → Control scheme)
| Scheme | Behaviour |
|---|---|
| Mouse / touch drag: tilt board | One-finger drag tilts the board (default). Extra fingers are ignored. |
| Keys / touch stick: move marble | Touch and drag anywhere: a floating stick pushes the marble. It keeps its momentum, so braking means pushing the other way. |
| Device tilt: tilt board | Tilting the phone tilts the board. Touching the screen temporarily overrides the sensors. |
| Device tilt: move marble | Tilting the phone pushes the marble (analogue: a bigger tilt pushes harder). |

Device tilt is calibrated to however you hold the phone when a level starts. A **Recenter** button (HUD) and
**Recalibrate tilt** (pause menu) re-zero it. Tunables: tilt range (°), sensitivity, smoothing, gyroscope on/off,
invert left/right and forward/back.

The accelerometer gives absolute inclination but is jittery; the gyroscope is smooth but drifts. Plop fuses
them with a complementary filter. Because sensor sign conventions are easy to get wrong, the provider checks
itself at runtime (accelerometer z sign, gyro direction vs accelerometer motion) and the invert toggles remain.
**This has not been tried on a real device yet** — see "Verification" below.

## Other mobile behaviour
Landscape only (both landscape directions) · Android Back = Esc (pause in a level, exit dialog on the menu) · app going to the
background pauses the level · screen stays awake during play · safe-area (notch) aware · larger touch targets ·
Low graphics preset on first run · `ETC2/ASTC` texture import enabled · Mobile renderer (Vulkan).

## Building the APK
Normally by CI: push a tag (`git tag v0.2.0 && git push --tags`); the `android` job exports `Plop-android.apk`
and the `release` job attaches it to the GitHub Release together with the Windows and Linux builds.
Without secrets the APK is **debug-signed**: installable by sideloading, fine for testing, not for the Play Store.
For a release-signed APK add these repository secrets (Settings → Secrets and variables → Actions):
`ANDROID_KEYSTORE_B64` (`base64 -w0 my.keystore`), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`.
(The key password must equal the keystore password, or extend the workflow.) Never commit keystores.

Locally: install Android Studio's SDK + JDK 17, set the paths in *Editor → Editor Settings → Export → Android*,
then *Project → Export → Android*. The preset uses the prebuilt template (no Gradle). A Play Store upload needs an
AAB, which requires switching on Gradle builds in the preset (not set up).

Package name: `io.github.abrahamny.plop` (change it in `export_presets.cfg` before publishing anywhere).

## Verification status (be honest about what has not been run)
* Verified here: all input logic unit-tested (touch stick/drag, second-finger rejection, tilt maths, filter
  convergence, gyro-sign detection); touch HUD rendered; Linux and Windows exports produced and the Linux build booted;
  the Android export preset passes Godot's validation except for the SDK (not available in this sandbox).
* **Not verified:** the APK build itself (the CI `android` job has never run), installing/running on a device,
  real sensor behaviour and axis directions, performance on phones, safe-area insets on a real notch.
* First things to check on a device: (1) it launches in landscape; (2) one-finger drag tilts; (3) in the tilt
  schemes the board tilts the same way as the phone — if not, use the invert toggles and report it; (4) Back button.

## Gotchas found on a real device
* Godot keeps the motion sensors **off** unless `input_devices/sensors/enable_accelerometer` / `enable_gyroscope`
  are on in the project settings (they are now); otherwise `Input.get_accelerometer()` is always zero.
* `display/window/handheld/orientation`: 4 = sensor landscape. 6 = *any* orientation (this shipped by mistake and
  made the game open in portrait). `tests/run_tests.gd` now guards both settings.
