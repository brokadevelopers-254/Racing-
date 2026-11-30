# Gate 2.5 — Visual, vehicle, environment and audio modernization

Branch: `gate2.5/visual-audio-modernization`
Engine: Godot 4.7.2 stable, Mobile renderer, GDScript, landscape, Android-first.

This document records what actually shipped, how to reproduce it, and what is still
not true. It does not claim completion for anything that was only compiled.

## What changed

### Vehicle art (Phase C)

* Original GLB vehicles authored by the parametric pipeline in `Tools/AssetForge/`
  (`gltf.py`, `build_vehicles.py`) — a Blender-replaceable authoring chain, because Blender is
  not installable in this build environment. Output:
  `GodotProject/assets/vehicles/{rally,nganya,safari}_l{0,1,2}.glb` plus
  `GodotProject/data/vehicle_art.json` (metrics, wheel pivots, markers, palette, catalogue copy).
* Triangle counts: rally 4686 / 2702 / 2110, nganya 4456 / 2412 / 1556, safari 4744 / 2808 / 2168.
  All 9 files total 1.1 MiB.
* `scripts/vehicle/vehicle_art.gd` resolves and instantiates the LOD-0 model, finds the four
  wheel nodes, and exposes material-name helpers for paint and lamp retinting.
* `stylized_vehicle.gd` loads the GLB when present and falls back to the Gate 2 procedural
  shell when it is missing or broken, so a bad import can never produce an invisible car.
* Handling data in `data/vehicle_configs.json` is untouched: power, grip, mass and speed caps
  are identical to Gate 2 (asserted by the existing handling suite: 0–100 km/h 2.65 s rally,
  185.3 km/h measured top speed, etc.).

### Nairobi CBD environment (Phase D)

`scripts/world/city_generator.gd` was rewritten (≈900 lines) behind the same
`generate(track) -> Array` contract:

* Thin tarmac slabs (top ≈ y 0.02) with raised pavements and kerbs, lane dashes, edge lines,
  median paint and palms, drains, crosswalks and traffic signals at junctions, five
  roundabouts with planted islands and ring paint.
* Procedural facade atlases (office grid, stone, shopfront, glass curtain) generated as
  `ImageTexture` with per-building UV scale; towers get retail bands, cornices, setbacks,
  rooftop plant, antennas and Label3D signage.
* Landmarks rebuilt as silhouettes: KICC, Times Tower, Parliament, Nyayo Stadium, Railway
  Station, Afya Centre, Jamia Mosque, Uhuru Park monument, Archives.
* Expressway rebuilt as a viaduct with ~9.2 m soffit clearance and a lit underside — this is
  the fix for the dark band across the top of the old gameplay screenshot.
* Street furniture instanced via `MultiMesh` groups; matatu stages; `GraphicsProfile` drives
  prop view distance and prop shadow casting.
* Track data, checkpoint order, spawn, circuit length and data hashes unchanged (track-data
  suite still passes: 48 checks).

### Garage showroom (Phase E) and main menu (Phase F)

* `scripts/ui/vehicle_stage.gd` — self-contained `SubViewportContainer` studio: own world,
  cyclorama, warm key with shadows, cool rim spot, omni fill, turntable with emissive ring,
  cinematic orbit camera, drag/touch orbit, `show_vehicle`, `set_paint`,
  `set_camera_preset`, `stage_stats`.
* `scenes/menus/garage.tscn` + `scripts/menus/garage.gd` — full-bleed stage, left information
  column, stat bars computed from `VehicleConfig` (top speed, acceleration = engine force /
  mass, handling = max steer rate, grip = lateral grip, nitro = multiplier), three paint
  swatches per car read from `vehicle_art.json`, prev/next, race, back. Paint choice persists
  through `SaveManager` and is applied to the car in the race scene.
* `scenes/menus/main_menu.tscn` + `scripts/menus/main_menu.gd` — live 3D hero car on the stage
  with a slow camera orbit, styled menu column, best-lap readout, and an options panel with
  six volume sliders, graphics quality (low/medium/high) and frame cap, all persisted.
* `scripts/ui/ui_theme.gd` — shared palette, display font (`heading_font`), panel/button
  styles, stat rows. Used by menu, garage and HUD.
* HUD: `hud_controller.gd` now applies the shared theme, enlarges the speed/gear/lap type and
  adds a live tachometer strip. All unique node names, touch targets and multitouch
  ownership are unchanged (mobile layout suite: 192 checks still pass).
* Checkpoint gates: structural frame, emissive edge strips, lit underside, chequered finish
  banner and gate signage. Collision/detection unchanged.
* `nairobi_cbd.tscn` atmosphere: warm low sun (1.6 energy, 0.6° angular size), hazy sky
  gradient for aerial perspective, glow pass, ACES tonemapping, warmer fog with sun scatter.

### Audio (Phase G)

See `Documentation/AssetPipeline/AUDIO_AUDIT.md` for the full inventory, the `Racing-Sound`
access failure and per-asset licensing. Summary: 22 original OGG assets (309 KiB), six buses,
persisted volumes, layered per-car engine, tyre slip, wind, nitro, impacts, race cues, UI
pool that keeps working while paused, menu music and city ambience.

### Graphics quality (Phase H)

`scripts/core/graphics_profile.gd` (autoload `GraphicsProfile`) applies documented Godot
knobs only: shadow atlas 512/1024/2048, MSAA off/2x/4x, FXAA on high, 3D resolution scale
0.8/1.0/1.0, mesh LOD threshold 3.0/1.5/1.0, prop shadows off on low, prop draw distance
140/220/320 m. The world builder and camera read the profile; the renderer never changes.

## Reproducing

```bash
godot --headless --path GodotProject --editor --quit
godot --headless --path GodotProject --script res://tests/run_tests.gd
godot --headless --path GodotProject res://tests/vehicle_probe.tscn
godot --headless --path GodotProject res://tests/session_probe.tscn
```

Asset regeneration (Python 3 standard library only):

```bash
python3 Tools/AssetForge/build_vehicles.py     # GLBs + data/vehicle_art.json
python3 Tools/AssetForge/build_audio.py        # OGGs + data/audio_manifest.json
python3 Tools/AssetForge/build_vehicles.py --check   # fails if data is stale
python3 Tools/AssetForge/build_audio.py --check
```

## Results in this environment

| Check | Result |
| --- | --- |
| Headless editor load (`--editor --quit`) | exit 0, no script parse errors |
| `tests/run_tests.gd` | **952 checks, 0 failed, 0 of 10 suites failing** |
| `vehicle_probe.tscn` | 44 checks, 0 failed |
| `session_probe.tscn` | 49 checks, 0 failed (routing, pause/resume/restart, settings persistence) |
| New suites | `test_art_assets` (118), `test_audio_assets` (325), `test_graphics_profiles` (66) |

## Limitations — read before approving

1. **No real rendered screenshots.** This build environment has no GPU, no Vulkan ICD, no
   Mesa software GL and no X server, so Godot cannot produce a frame. `Documentation/Gate25/previews/*.png`
   are CPU raster previews of the GLB geometry produced by `Tools/AssetForge/preview_render.py`.
   They prove the models exist and their silhouettes read; they are **not** evidence of
   in-engine lighting, materials or HUD layout. A rendered capture must be taken on a device or
   a GPU machine before this gate is visually approved.
2. **No Android APK was produced here.** No JDK and no Android SDK are installed; the CI
   workflow exports the APK. Nothing in this branch was verified on a phone.
3. **No performance measurement.** 30/60 FPS remain goals. No frame-time capture was possible
   without a GPU.
4. `Racing-Sound` is inaccessible (404 / no credentials). Audio is original synthesis, not
   recorded material; see the audit.
5. Night and wet-road presets are designed but not implemented; there is no weather system.
6. Buildings/roads/landmarks are procedural runtime geometry, not sculpted DCC assets with
   baked lightmaps. They are a large improvement over greybox but not final art.
7. City audio is a 2D bed; positional traffic emitters are not placed yet.
8. `session_probe` reports pre-existing ObjectDB leaks at exit; they do not fail any check.
