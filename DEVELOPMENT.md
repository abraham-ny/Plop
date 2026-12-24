# Plop — development notes

Godot 4.7 (4.7.2 tested), GDScript. Forward+ on desktop, Mobile renderer override for Android (`project.godot`).

## Run / test
```
godot --path . --editor                                  # open
godot --headless --import                                # (re)build the global class cache after adding class_names
godot --headless --fixed-fps 120 -s res://tests/run_tests.gd   # 99 checks: RNG, generation, determinism, geometry,
                                                         # progression, persistence, outbox, board dynamics, physics
godot --path . -- --level --type=raised                  # jump straight into a level (dev flags: see core/bootstrap.gd)
godot --path . -- --debugger                             # maze debugger
```
Screenshots without a GPU: `xvfb-run` + Mesa lavapipe, `--rendering-driver vulkan --rendering-method mobile`,
`-- --level --shot=/tmp/x.png --frames=25`.

## Status (honest)
| Area | State |
|---|---|
| Generation (5 algorithms, profiles, validator, retries+fallback, versioning) | Implemented, unit-tested (300 mazes) |
| Geometry (carved + raised, holes, merged collision) | Implemented, tested + rendered |
| Board weight (damped spring) / marble RigidBody3D / fall + finish | Implemented, physics-tested headless |
| Wood + glass shaders | Compile and render under Mobile/lavapipe; look **not** judged on real GPU; swirl/galaxy/chrome/crystal not yet visually reviewed |
| Android: touch tilt/stick, device-tilt schemes, back button, safe area, APK preset + CI | Logic unit-tested; **APK build and on-device behaviour unverified** (docs/ANDROID.md) |
| Camera modes (incl. first-person board view), input schemes (mouse tilt / keyboard moves marble / keyboard tilts board), free play, loading overlays | Implemented; mouse/keyboard path run; gamepad, touch, accelerometer **untested on hardware** |
| Audio | Procedural placeholders (synthesised), velocity-driven; **never listened to** — tune by ear |
| Home, settings, marble editor, shop, achievements, level list, update dialog | Implemented; home + gameplay rendered; other panels not screenshot-verified |
| Persistence / outbox | Implemented, unit-tested (atomic write, backup recovery) |
| Apps Script backend | Written, **never deployed or run** |
| ApiClient / UpdateManager / Windows updater script | Written, **never run against a real server** |
| GitHub workflow | Written, never executed; Android job not enabled |

## Architecture
`scripts/generation` is pure data/logic (no nodes) → `MazeGeometryBuilder` → `MazeBoard` (AnimatableBody3D).
`BoardController` drives the board in the physics tick; `Marble` is a RigidBody3D with fixed physics constants.
`Gameplay` wires board, marble, `CameraRig`, HUD and overlays. Autoloads (global services only): SaveManager, Prefs,
AudioManager, GraphicsManager, InputManager, Game, ApiClient, UpdateManager. Tests never reference autoloads.

## Gotchas found
* `resize()` on packed arrays does not zero memory (seen in 4.3) → always `fill(0)` (caused non-deterministic mazes).
* A method named `randf` on a class is shadowed by the global `randf()` inside that class → `PlopRng.next_float`.
* Generator spec v1 is frozen by tests; any behaviour change needs `GENERATOR_VERSION` bump.
* `Node3D.get_global_transform_interpolated()` did not exist in 4.3 (added later), so the camera uses plain `global_position`.

## Known limitations / deviations
* `narrow_frequency` only narrows corridors globally; `obstacle_density` is unused (no obstacles yet).
* Holes never sit on the solution path (they would be unavoidable in corridors); they punish wrong turns.
* Contact shadows approximated by shadow maps (+SSAO on Forward+).
* SQLite not used (needs per-platform native extension) → versioned JSON.
* Cosmetic purchases with real money are not implemented (no store integration); nothing pretends to succeed.
* Default font only; no shipped font/texture assets (wood and glass are procedural).
