# Gate 2.6 — Nairobi CBD World Transformation

Branch: `gate2.6/nairobi-world-transformation` (from `main` @ the Gate 2.5.1 merge)
Engine: Godot 4.7.2, **Mobile** renderer, Android-first.

This is a continuation of the existing game, **not a rewrite**. The track file
`GodotProject/data/nairobi_track.json` is authoritative and untouched: spawn
(-168, -50.5, heading π/2), the seven checkpoint gates, the 1326.3 m circuit, lane
direction, handling, nitro, drift, chase camera, pause/resume, scene routing,
garage paint, audio lifecycle, save schema, package id `com.nairobiracing.game`,
the Android export preset and `CityGenerator.generate(track) -> Array` all keep
their contracts.

What changes is **what the world looks like around those coordinates**.

## 1. What was built

### Architectural kit (`scripts/world/nairobi_kit.gd`)

New parametric kit that replaces the previous box-and-window generator:

* Six building families — tower, glass office, commercial, colonial, retail,
  residential — with podiums, setbacks, cornices, parapets, roof plant, water
  tanks, antennas, billboards, balconies and storefronts with awnings.
* Facades are built from **real piers, spandrels, sills and floor bands** around
  a recessed glazing plane with a mullion grid, on all four elevations.
* Procedural plaster, pavement and roof textures (no image files), shared
  material families, and a merge step that commits one `ArrayMesh` per material.
* Bodies are inset 0.4 m so recessed glazing and proud piers read from outside;
  facade normals point outward on every face (a `+Z`/`-Z` swap was found and
  fixed during visual review).

### City generator (`scripts/world/city_generator.gd`)

* Every authoritative block that does not overlap a landmark is now a detailed
  building (11 built, 9 skipped as landmark duplicates), plus **28 deterministic
  street-wall infill buildings** that close gaps without touching the track data.
  Infill slots reject landmarks, Uhuru Park, the Expressway corridor, checkpoints,
  the spawn area, existing blocks and every carriageway.
* Ten hero landmarks keep their authoritative positions: KICC (terracotta drum,
  ribbed shaft, mushroom crown), Times Tower (tapered glass slab with fins and a
  lit crown), Parliament (colonnade, wings, dome), Nyayo Stadium (elliptical bowl),
  Railway Station, Afya Centre, Jamia Mosque, Uhuru Park (lawns, paths, lake,
  benches, sign, monument), Archives and UoN Towers.
* Uhuru Park is a real park: mown lawn, gravel paths, lake, benches, hedges,
  flower beds, the "UHURU PARK" entrance sign and instanced trees.
* The Expressway is a complete viaduct: deck, soffit, twin girders, cross girders,
  edge beams, concrete parapets, noise barriers, lamps, soffit light strips and
  tapered pier columns. Measured girder soffit clearance is **7.9 m**.
* Street furniture and vegetation are **26 MultiMesh groups / 2,565 instances**.
* A paved apron under every building and a procedural urban ground material tie
  the blocks to the street.

### Lighting (`scripts/world/environment_profile.gd`)

Four presets — `golden_hour` (shipped default), `bright_day`, `sunset`, `night` —
applied by `track_scene.gd` before generation. The preset only changes the
`WorldEnvironment` and the sun; geometry is untouched. Golden hour uses a low warm
key (energy 1.85), cool sky fill, Filmic tonemapping, soft glow and light dust
fog (0.00085) instead of the previous pale, milky environment.

Details and the palette: [ART_DIRECTION.md](ART_DIRECTION.md).

## 2. Preserved contracts

* `nairobi_track.json` is byte-identical; landmarks and checkpoints are never
  moved. The test suite compares the serialized landmark and checkpoint arrays
  before and after generation.
* `CityGenerator.generate(track)` still returns the seven checkpoint gates.
* `rendering_method.mobile` stays `"mobile"`; Low / Medium / High profiles remain
  and are applied by `track_scene.gd` through `CityGenerator.set_quality`.
* No handling, drift, camera, HUD, audio, save or export changes were made in
  this gate.

`CityGenerator` is now caller-driven for quality: it no longer reads
`GraphicsProfile` itself, so a test can set a profile deterministically. The race
scene applies `GraphicsProfile.prop_view_distance()` and
`GraphicsProfile.prop_shadows_enabled()` before `generate()`, preserving the
in-game behaviour.

## 3. Verification

Run from the repository root:

```bash
godot --headless --path GodotProject --editor --quit
godot --headless --path GodotProject --script res://tests/run_tests.gd
godot --headless --path GodotProject res://tests/vehicle_probe.tscn
bash Tools/ci/run_probe.sh "$(command -v godot)" GodotProject res://tests/session_probe.tscn 240
node Tools/Migration/validate_godot_data.mjs
python3 Tools/AssetForge/build_vehicles.py --check --strict
python3 Tools/AssetForge/build_audio.py --check
```

| Check | Result in this environment |
| --- | --- |
| Editor import (`--editor --quit`) | passes, no script errors |
| `run_tests.gd` | **1,305 checks, 0 failed, 12/12 suites** |
| World environment suite | **196 checks** (landmark preservation, street geometry, placement, material reuse, MultiMesh, LOD, quality profiles, Expressway clearance, determinism, cleanup, lighting preset) |
| `vehicle_probe.tscn` | **44 checks, 0 failed** |
| `session_probe.tscn` | **49 checks, 0 failed** (settings/save, scene routing, pause/resume/restart) |
| `validate_godot_data.mjs` | 58 checks pass |
| AssetForge vehicles `--check --strict` | passes (LOD0/1/2 sizes unchanged for all three cars) |
| AssetForge audio `--check` | passes, 24 assets / 579.7 KiB |
| Track determinism | `run_tests.gd` regenerates the city twice and compares stats + shell signature |

The exact check total is printed by the runner. The world suite includes the
lighting-preset, infill and scene-node assertions added in this gate.

## 4. Render evidence

The PNGs in `Documentation/Gate26/previews/` are **real renders of the running
game**, captured through `res://tools/render/render_capture.tscn` with the Mobile
renderer, autoloads, save data and the actual race scene loaded.

They were produced on **Mesa `llvmpipe` (CPU Vulkan) under Xvfb**, because this
environment has no GPU and no Android device. They are engine renders used for
art review; they are **not** phone frames and are never presented as FPS evidence.

| Preview | Camera | Shows |
| --- | --- | --- |
| `cbd_aerial.png` | (-185, 52, -135) → (-150, 8, -45) | CBD massing, Uhuru Highway, park edge, expressway viaduct |
| `spawn_chase.png` | chase camera at spawn | the selected car (Nganya) on the road, lane paint, pavement, city edge |
| `kicc.png` | (-74, 28, -44) → (-18, 40, 10) | KICC crown and conference drum from street level |
| `times_tower.png` | (-110, 80, 120) → (-22, 55, 80) | Times Tower's tapered shaft, fins and lit crown |
| `parliament.png` | (-120, 40, 30) → (-58, 20, 10) | Parliament's clock tower, wings and dome |
| `uhuru_park.png` | (-166, 30, 70) → (-128, 4, 12) | lawns, paths, lake, benches, trees, monument |
| `expressway_underpass.png` | (-162, 4.5, -6) → (-120, 7, -48) | girder soffit, piers and deck over the road |
| `intersection.png` | (-70, 26, -8) → (-96, 2, -45) | junction, stop bars, signals, road markings |
| `facade_closeup.png` | (-40, 3.2, -46) → (-56, 11, -62) | piers, spandrels, sills and glazing grid from street level |
| `road_closeup.png` | (-46, 1.7, -45) → (14, 1.4, -45) | asphalt, lane dashes, kerbs, pavement from car height |
| `cbd_panorama.png` | (-270, 150, -230) → (-40, 0, 60) | full circuit and skyline under the golden-hour sky |
| `nyayo_stadium.png` | (-215, 60, 215) → (-158, 10, 256) | Nyayo's stepped bowl, shadowed pitch and floodlight masts |
| `afya_centre.png` | (108, 38, 132) → (162, 30, 86) | Afya Centre's glazed cylinder and surrounding blocks |
| `garage_nganya.png` | garage `hero` orbit | the Nganya in the garage under the new lighting preset |
| `drive_sequence.gif` | chase camera, scripted throttle + steering | a short gameplay run with **real steering input** (right, then left), not a camera-only flyby |

The steering capture uses the harness's `--drive --steer` flags, which press the
actual `accelerate`, `steer_right` and `steer_left` actions and save a frame every
4 simulation frames. `render_capture.gd` prints the rendered vehicle LOD and
triangle count with every shot.

Reproduce a single frame (Xvfb/Mesa recipe):

```bash
godot --path GodotProject --rendering-driver vulkan --rendering-method mobile \
  --audio-driver Dummy res://tools/render/render_capture.tscn -- \
  --scene=res://scenes/tracks/nairobi_cbd.tscn --out=/tmp/shots/kicc.png \
  --frames=6 --size=960x540 --hide_hud \
  --camera_pos=-74,28,-44 --look=-18,40,10
```

## 5. Known limitations

* **No debug APK was built here.** This environment has no Android SDK, JDK or
  Godot export templates, so the APK must come from the existing
  `.github/workflows/android-apk.yml` job, which runs the same test suite, both
  probes and uploads the debug APK artifact.
* **No GPU/device performance data.** See [PERFORMANCE.md](PERFORMANCE.md) for
  what was measured (structural counts) and what was not (frame times, memory).
* **The pull request could not be opened from this environment** (no GitHub
  credentials in the workspace). The branch is ready to open at:
  `https://github.com/brokadevelopers-254/Racing-/pull/new/gate2.6/nairobi-world-transformation`
* Renders are 960×540 CPU frames (the GIF frames are captured at 512×288, then
  scaled to 768×432 for playback); shadows and anisotropy were left at shipped
  settings, so they look softer than a phone GPU would produce.
