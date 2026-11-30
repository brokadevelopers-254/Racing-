# Gate 2 — Premium vehicle gameplay

**Status: implemented and verified headlessly / in CI.** Gate 0 and Gate 1 are
unchanged in substance; the map data, coordinate contract, generated JSON and
Android export preset are preserved. This file records what Gate 2 added, the
numbers the automated suites actually measured, and exactly what still needs a
physical Android device.

Branch: `gate2/premium-vehicle` (based on the merged Gate 1 `main`), pull request
[#2](https://github.com/brokadevelopers-254/Racing-/pull/2).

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
| GDScript suites (data, race, vehicle, handling, drift, camera, mobile layout) | **435 checks, 0 failed** |
| In-scene vehicle probe (physics, art, effects, camera, collision, touch) | **41 checks, 0 failed** |
| Frame-rate determinism | 30/60/144 Hz within 1.4 m/s and 0.12 rad over 3 s |
| Touch layout | 6 aspect ratios incl. 19.5:9 and 4:3, plus safe-area inset; ≥ 66 px targets, no overlap |
| Existing Gate 0/1 regressions | legacy suite pass, SimHarness 108/108, Unreal validator 42 checks, Godot validator 58 checks, no data drift |
| Boot/menu and CBD scene smoke | exit 0, no script errors |
| Android debug APK | **green** — 17/17 steps, including the Gate 2 probe, export and upload ([run 46363107222](https://github.com/brokadevelopers-254/Racing-/actions/runs/46363107222)) |

Artifact: `NairobiRacing-debug-apk-d82cea2d03936da795478f96cb983bd5aec09524`,
**28,285,984 bytes** (the PR merge SHA is used in the artifact name). The `CI`
workflow for the same push is green too
([run 46363107155](https://github.com/brokadevelopers-254/Racing-/actions/runs/46363107155)).
Neither run proves anything about device behaviour.

The probe drives the real car through the real physics server: 3 s of throttle,
steering, handbrake slide + smoke, recovery, nitro acceleration without
instability, a wall impact that fires `impacted` and removes speed, camera
ground/clip behaviour, generated geometry counts, and simultaneous
accelerator+brake+steer touches. It prints static memory and draw calls; the
headless renderer reports 0 draw calls, so those are not renderer measurements.

## Not verified — requires the physical device pass

This environment has no display, no touch panel and no Android hardware, so the
following are **explicitly not claimed**:

- Install and launch of the APK on a real phone; controller mapping.
- Frame rate at the 30 and 60 FPS targets, frame pacing and touch latency.
- Memory in the Android runtime (the 34 MB figure above is headless desktop
  static memory and must not be quoted as device memory).
- Thermal behaviour, battery drain and sustained performance.
- Visual review of the car models, materials, reflections, lights, smoke, skid
  marks and camera composition. The probe checks counts and materials, not how
  they look.
- Audio quality (engine tone is still the Gate 1 placeholder synthesiser).

### Device pass checklist

1. Install `NairobiRacing-debug-apk-*` from the latest green `Android APK` run.
2. Set the target to 60 FPS in pause; tap the speed readout to show FPS/frame
   time/memory/draw calls. Repeat with 30 FPS. Record 1–2 minute samples in a
   race and in free drive.
3. Drive a full lap with touch only: steer + throttle + nitro simultaneously,
   handbrake drift through a roundabout, recover without spinning.
4. Note any thermal throttling, frame drops, camera clipping, control dead
   zones, or effects artifacts; attach screenshots/video.
5. Only after this pass should Gate 3 (rivals/traffic) build on the handling.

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
