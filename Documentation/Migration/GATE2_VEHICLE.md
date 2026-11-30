# Gate 2 — Premium vehicle gameplay

**Status: implemented, reviewed and verified headlessly / in CI. Physical-device
acceptance is outstanding.** Gate 0 and Gate 1 are unchanged in substance; the
map data, coordinate contract, generated JSON and Android export preset are
preserved. This file records what Gate 2 added, the review findings and fixes,
the numbers the automated suites actually measured, and exactly what still needs
a physical Android device.

Feature branch: `gate2/premium-vehicle`, pull request
[#2](https://github.com/brokadevelopers-254/Racing-/pull/2).
Acceptance branch: `gate2/acceptance`, pull request
[#3](https://github.com/brokadevelopers-254/Racing-/pull/3) (review fixes,
visual review, session probe and the device checklist). **Gate 3 must not start until the device pass
in [GATE2_DEVICE_ACCEPTANCE](GATE2_DEVICE_ACCEPTANCE.md) is signed off.**

## What changed

| Area | Implementation |
| --- | --- |
| Handling | `scripts/vehicle/vehicle_dynamics.gd` — pure arcade model: engine power falloff, light drag, grip-budget lateral tyres, bicycle-model steering clamped by grip, self-aligning recovery, handbrake grip cut. |
| Controller | `scripts/vehicle/arcade_vehicle_controller.gd` — `CharacterBody3D` motion, four-raycast suspension presentation, body pitch/roll, wheel spin/steer, collision energy absorption, nitro, drift, telemetry. No physics addon. |
| Drifting | `scripts/vehicle/drift_system.gd` (scoring/combo/grace/cancel), handbrake slide in the model, tyre smoke + skid marks, HUD drift panel and bank popups. |
| Nitro | Existing recharge state machine retained (`nitro_controller.gd`), now drives acceleration, exhaust flames, FOV kick, camera rumble and HUD meter. Grip is untouched by boost. |
| Camera | `scripts/camera/vehicle_camera_rig.gd` + pure `camera_rules.gd`: drift-aware chase heading, speed boom/FOV, damage shake, terrain probe, wall clip cast. |
| Mobile HUD | `scripts/ui/mobile_controls.gd` rewritten: analog left-thumb wheel, right-thumb accelerator/brake/handbrake/nitro, safe-area layout, multi-touch ownership, pure `compute_layout()`; `race_hud.tscn` restyled with nitro meter, drift score/combo, speed streaks, pause. |
| Visuals | `scripts/vehicle/stylized_vehicle.gd`: lofted low-poly silhouettes for all three cars, clearcoat paint, tinted glass, wheels with rims/spokes, emissive head/brake lights, spot headlights, plate, variant details (wing, roof rack, bull bar, light bar). `vehicle_effects.gd` and `skid_marks.gd` handle smoke, flames and marks. |
| Settings | Persisted 30/60 FPS target (`Engine.max_fps`), performance overlay (tap the speed readout), pause-menu FPS switch. |
| Environment | Procedural sky with sky reflections, warmer sun, glossy tarmac, fog retained. Mobile renderer, no SSR/SSAO/glow, no new dependency. |

## Handling model in one paragraph

Longitudinal acceleration comes from `engine_force_n / mass`, tapered by speed,
with light rolling/aero drag and a hard speed clamp. Steering angle is
speed-sensitive (34° lock shrinking to ~15° at the cap) and yaw follows
`v · tan(δ) / wheelbase`, clamped by both the vehicle's maximum yaw rate and the
available lateral grip (`lateral_grip × 1.55 × downforce`, m/s²). Rotating the
body while world velocity keeps its direction creates slip; the lateral tyre
force pulls velocity toward the nose but saturates, so a committed slide
persists. The handbrake cuts lateral capacity to roughly 45–52 % and allows the
body to rotate past the grip limit, which is what produces a drift. A
self-aligning term (`slip × 2.8 × speed factor`) pulls the nose back toward the
travel direction when the handbrake is released, giving controllable recovery
rather than a spin. All per-car numbers still come from
`data/vehicle_configs.json`; no per-car values are hardcoded.

Derived (not data) handling character still differs per car through mass,
engine/brake force, steering rate, grip and drift grip:

| Car | Mass | 0–100 km/h (measured) | Peak drift slip (measured) | Sustained speed @32 s | Data cap |
| --- | --- | --- | --- | --- | --- |
| Safari Rally GT | 1380 kg | **2.65 s** | **41°** | **230.4 km/h** | 230 km/h |
| Nganya 111 Turbo | 2050 kg | **2.93 s** | **58°** | **212.4 km/h** | 212 km/h |
| Savannah V8 Cruiser | 2320 kg | **2.80 s** | **47°** | **205.2 km/h** | 205 km/h |

Measured rally braking distance, 100–0 km/h: **25.3 m**.

## Drift scoring rules

- Start: |slip| ≥ 12° and speed ≥ 8.5 m/s (30.6 km/h); keep alive while |slip| ≥ 7°.
- Points: 42/s × angle factor × speed factor × combo.
- Combo grows one step every 2.2 s of continuous drift, capped at ×5.
- A short correction has an 0.85 s grace window before the run banks.
- A hard impact (severity ≥ 0.55, scaled from lost planar velocity) cancels the
  un-banked score instead of banking it.
- Totals and best single drift are session values, shown on the results panel.

## Automated verification

Run from the repository root (Godot 4.7.2 headless):

```bash
godot --headless --path GodotProject --script res://tests/run_tests.gd
godot --headless --path GodotProject res://tests/vehicle_probe.tscn
```

| Check | Result |
| --- | --- |
| GDScript suites (data, race, vehicle, handling, drift, camera, mobile layout) | **443 checks, 0 failed** |
| In-scene vehicle probe (physics, art, effects, camera, collision, touch) | **43 checks, 0 failed** |
| Session probe (save/settings on disk, pause, resume, restart, scene routing) | **49 checks, 0 failed** |
| Frame-rate determinism | 30/60/144 Hz within 1.4 m/s and 0.12 rad over 3 s |
| Touch layout | 6 aspect ratios incl. 19.5:9 and 4:3, plus safe-area inset; ≥ 66 px targets, no overlap |
| Existing Gate 0/1 regressions | legacy suite pass, SimHarness 108/108, Unreal validator 42 checks, Godot validator 58 checks, no data drift |
| Boot/menu and CBD scene smoke | exit 0, no script errors |
| Android debug APK | **green** — export, upload and the Gate 2 session probe ([run 46376872123](https://github.com/brokadevelopers-254/Racing-/actions/runs/46376872123)) |

Artifact of the acceptance head: `NairobiRacing-debug-apk-7ca7e71c1aa009c431d572eec6ca2a429e9f8929`,
**28,288,189 bytes**, SHA-256 `1686ddaa…238a9` (the PR test-merge SHA is used in
the artifact name, so it changes whenever the head moves). The `CI` workflow for
the same commit is green too
([run 46376872111](https://github.com/brokadevelopers-254/Racing-/actions/runs/46376872111)).
The earlier Gate 2 build (`d82cea2d…`, 28,285,984 bytes, run 46363107222) does
not contain the fixes below. Neither run proves anything about device behaviour.

The probe drives the real car through the real physics server: 3 s of throttle,
steering, handbrake slide + smoke, recovery, nitro acceleration without
instability, a wall impact that fires `impacted` and removes speed, camera
ground/clip behaviour, generated geometry counts, and simultaneous
accelerator+brake+steer touches. It prints static memory and draw calls; the
headless renderer reports 0 draw calls, so those are not renderer measurements.

## Review of PR #2 — findings and fixes

The Gate 2 branch was reviewed for architecture, integration and unintended
changes. The architecture held up: one pure model owns handling
(`VehicleDynamics`), `CharacterBody3D` owns collision, one controller integrates
them, `CameraRules`/`DriftSystem`/`RaceRules` stay pure, and the HUD only renders
telemetry. The review did find seven real defects, all fixed on
`gate2/acceptance`:

| # | Defect found | Effect before the fix | Fix | Regression test |
| --- | --- | --- | --- | --- |
| 1 | `RaceManager` never left `COUNTDOWN` | the whole race stayed in a non-driving state, so **pause did nothing** and restart could never be reached | transition to `RACING` when the countdown ends (`race_manager.gd`) | session probe: countdown → `RACING` |
| 2 | `PAUSED → COUNTDOWN` was illegal | pause menu **Restart silently failed** for a race session (unpaused, still paused state, no reload) | added the transition (`game_state.gd`) | `test_race_rules`, session probe restart |
| 3 | mobile controls ran while the tree was paused | tapping a pause-menu button that overlaps a pedal **pressed throttle/steering**, leaving it stuck after resume | input ignored while paused, `release_all()` on exit (`mobile_controls.gd`) | session probe touch-while-paused |
| 4 | `DriftSystem._bank()` reset the combo before emitting | every bank popup showed **×1**, never the earned multiplier | capture the final multiplier before reset (`drift_system.gd`) | `test_drift_system` multiplier |
| 5 | speed streaks had a dead branch | faint streaks could remain drawn after the car stopped | redraw once when the last streak fades (`speed_lines.gd`) | visual inspection, no test |
| 6 | handbrake rear-wheel lock did nothing (`pass`) | rear wheels kept spinning during a handbrake drift | rear wheels freeze while locked (`arcade_vehicle_controller.gd`) | vehicle probe still passes wheel spin check |
| 7 | particle quads had no texture | smoke and flames rendered as **hard-edged squares** | one generated 64×64 radial gradient reused by both materials (`vehicle_effects.gd`) | probe material/emitter checks |

Gate 0/1 contracts were verified as intact rather than assumed:

- `git diff` against the merged `main` touches only `GodotProject/` scenes,
  scripts and tests, the Gate 2 docs, the CI workflows — no `Content/`,
  `GodotProject/data/`, `LegacyWebPrototype/`, `Source/`, export preset or
  `Tools/Migration` exporter changes.
- Data contracts still validate: Godot data **58 checks**, DataTable **42 checks
  across 7 tables**, C++ structural audit **54 files**, engine-free SimHarness
  **108/108**.
- Collision layers/masks, scene paths, the coordinate contract
  (`0 rad = north (-Z)`) and the `Android Debug` export preset
  (`com.nairobiracing.game`, arm64-v8a) are unchanged.

## Visual review of the generated cars

No display or GPU exists here, so the cars cannot be rendered by Godot. To
review them anyway, `tests/dump_vehicle_meshes.gd` dumps the **real triangles**
produced by `StylizedVehicle.build()` (world transforms and material colours)
and `Tools/Review/render_vehicle_preview.py` rasterises them with a small
software z-buffer. It is a geometry/material review, not a Godot render:
lighting, clearcoat, rim, reflections, shadows and particles are not shown.

![Gate 2 vehicles — software mesh preview](previews/gate2_vehicles.png)

The first preview showed problems that the count-based probe could not catch:

| Shortcoming seen | Cause | Change (same material count, no extra pass) |
| --- | --- | --- |
| **Wheels buried in the bodywork** — only a sliver of tyre visible | `track_half` (0.88–0.94) was narrower than the body skin (~0.98–1.02 m half width) | track widened to 0.93 / 1.00 / 0.98; wheel wells moved to the track edge and grown to 0.14 × 0.52 × 1.02 |
| **Cabin read as one black dome** | glass albedo was near-black (0.06, 0.09, 0.12) with no window breaks | glass lightened to a blue-grey tint; added a chrome beltline per side (2 boxes) |
| **Rally wing floated** above the boot on tall stays | stays 0.28 m tall, blade at 1.19 m | shorter stays, blade at 1.05 m, endplates added |
| **Matatu roof was an oversized shelf** | roof panel 1.62 × 3.4 m over a 1.88 m-wide cabin | panel 1.34 × 2.5 m; rack rails/bars pulled onto it |
| **Safari light bar hovered** over the roof | housing 1.53 m vs 1.54 m roof | housing seated on the roof cap |
| **Geometry below the tarmac** | arch/well boxes hung below y = 0 | all geometry now sits at y ≥ 0.00 (asserted in the probe) |

Triangle cost of the whole visual pass:

| Car | Triangles before → after | Mesh instances | Bounds (m) |
| --- | --- | --- | --- |
| Safari Rally GT | 2620 → **2668** (+48) | 61 → 65 | 2.19 × 1.44 × 4.46 |
| Nganya 111 Turbo | 2648 → **2672** (+24) | 66 → 68 | 2.37 × 1.94 × 4.92 |
| Savannah V8 Cruiser | 2592 → **2616** (+24) | 60 → 62 | 2.31 × 1.66 × 4.62 |

Remaining visual artifacts, accepted for this gate and recorded in the device
checklist: flat roof caps over the curved glass leave a ~1 cm gap at the outer
roof edge; wheel arches are blocky boxes; particles are unlit billboards; the
shell is drawn with culling disabled so its interior is visible through glass.

## Not verified — requires the physical device pass

This environment has no display, no touch panel and no Android hardware, so the
following are **explicitly not claimed**:

- Install and launch of the APK on a real phone; controller mapping.
- Frame rate at the 30 and 60 FPS targets, frame pacing and touch latency.
- Memory in the Android runtime (the 34 MB figure above is headless desktop
  static memory and must not be quoted as device memory).
- Thermal behaviour, battery drain and sustained performance.
- How the cars, materials, clearcoat, reflections, lighting, smoke, skid marks
  and camera composition actually look on a device. The software mesh preview in
  this document only proves geometry and albedo placement; it has no lighting,
  reflection, shadow or particle pass and is not a Godot render.
- Audio quality (engine tone is still the Gate 1 placeholder synthesiser).

### Device pass

The full, practical checklist — install verification, handling/drift/nitro/
camera/multitouch runs, 30 vs 60 FPS sampling, memory, thermal and battery
logging, and save/pause/scene-transition checks — is
[GATE2_DEVICE_ACCEPTANCE](GATE2_DEVICE_ACCEPTANCE.md). It records the exact
artifact (name, 28,288,189 bytes, SHA-256 `1686ddaa…238a9`), the `adb install`
steps and a sign-off table. Only after that pass is signed should Gate 3 build
on this handling.

### Installing the APK

```bash
# Artifacts → NairobiRacing-debug-apk-* on the green Android APK run
unzip NairobiRacing-debug-apk-*.zip
adb install -r build/NairobiRacing-debug.apk     # package com.nairobiracing.game
```

Debug QA build only: not release-signed, arm64-v8a only.

## Risks / notes

- Debug QA APK only; no release signing material is committed.
- The generated car art is original procedural low-poly work sized for the
  Mobile renderer (~470 body triangles plus wheels/details); it is not a
  substitute for a final art pass, but it is no longer a box placeholder.
- Handling values are tuned against the model and automated metrics, not yet
  against human feel on a device. Expect small changes after the device pass.
- `VehicleDynamics` owns planar motion; `move_and_slide()` owns collision
  resolution. This is deliberate and keeps handling testable, but any future
  physics feature must feed back through `sync_from_velocity()` /
  `absorb_collision()`.
- **Headless shutdown quirk:** Godot 4.7.2 headless occasionally deadlocks in
  engine shutdown after a run that swapped several 3D scenes. The session probe
  prints its result and calls `quit()` before that point; repeat runs hang ~half
  the time, while the vehicle probe (no scene swapping) never does. CI therefore
  runs the session probe through `Tools/ci/run_probe.sh`, which passes only when
  the probe reported `0 failed` **and** reached its quit call, and fails on any
  other timeout. This is a test-harness caveat, not a device finding.
