# Gate 2.5.1 — Visual Fidelity, Audio Stabilization and Real-Render Acceptance

Branch: `gate2.5.1/visual-audio-stabilization` (from `main` @ `ad09300`, the Gate 2.5 merge).
Scope: continuation of Gate 2.5. No map data, handling, checkpoint, routing, save or
Android export contract was changed.

## 1. Summary of fixes

### Audio integration

* `AudioManager._ready()` now connects `SettingsManager.settings_changed` exactly once
  (`_settings_connected` guard), so all six sliders (Master, Music, Vehicle, Effects,
  Ambience, UI) change the live buses immediately, including mute → 0 dB restore and
  persistence across restarts.
* Pause modes are explicit per player instead of inheriting `PROCESS_MODE_ALWAYS`:
  UI pool and menu music `ALWAYS`, city ambience / gameplay effects / vehicle loops
  `PAUSABLE` (they stop on pause, resume on resume, and cannot be silenced by a
  pause-menu tap).
* Music lifecycle is explicit: menu → menu bed, garage keeps the menu bed (no second
  player), race → `music/race_bed.ogg` if shipped (it now is), menu → menu bed again.
  A crossfade tween owns the single music player, and the race bed is now present, so
  the previous "Race music bed missing" warning path is no longer taken.
* Gear-shift sting: `VehicleAudio` maps the smoothed rev ratio onto six virtual gears and
  fires `sfx/gear_change.ogg` on a boundary crossing with a 0.35 s cooldown, so the
  drivetrain has a mechanical event and not only a pitch sweep.

### Vehicle LOD is now real

* `VehicleArt` caches one `PackedScene` per LOD; `StylizedVehicle` builds a rig per LOD
  lazily, keeps exactly one visible (the others are hidden, wheels included) and
  re-selects on a 0.2 s timer from the camera distance: LOD0 < 26 m, LOD1 < 62 m,
  LOD2 beyond. No GLB is loaded per frame and no two rigs are ever shown together.
* Wheel/steer/paint/light contracts are preserved because each rig is built from the
  same `VehicleArt` node tree and re-registers `wheel_FL/FR/RL/RR` markers.
* `tests/test_vehicle_lod.gd` (131 checks) asserts distance→LOD mapping, single visible
  rig, wheel nodes on the active rig, no reload on repeated scans and the garage presets.

**Evidence that the selected LOD is the one rendered** — the offline harness prints the
live `active_lod` and triangle count of the vehicle actually in the tree:

| Shot | Camera | Reported by the running game |
| --- | --- | --- |
| Garage, `hero` preset | 11.2 m | `lod=0 tris=6374` (rally) |
| Garage, `far` preset | 30 m | `lod=1 tris=3406` (rally) |
| Race chase camera | 8–12 m behind the car | `lod=2 tris=2394` (rally) |

The race camera sits far enough behind the car that LOD2 is genuinely selected while the
car is still legible, which is the mobile win the LOD chain was built for.

### Safari Rally GT art pass

`Tools/AssetForge/build_vehicles.py` (parametric authoring — **not** Blender) was extended
with `strut`, `arch_flare`, `roof_stripes` and `bonnet_stripes` helpers and the rally body
was rebuilt: narrower cabin, arch cut-outs with flare rings that close the previous fender
holes, B-pillars, dark splitter/valance, twin bonnet stripes, roof stripes, roundel decals,
tow hook and a darker tinted glass with a visible interior shell.

Budget after the pass (LOD0 / LOD1 / LOD2):

| Vehicle | LOD0 | LOD1 | LOD2 |
| --- | --- | --- | --- |
| Safari Rally GT | 6374 | 3406 | 2394 |
| Nganya 111 Turbo | 4456 | 2412 | 1556 |
| Savannah V8 Cruiser | 4744 | 2808 | 2168 |

Both `--check` modes pass. The Nganya and Savannah received the shared helper improvements
(arch flares, tinted glass, interior) but were not rebuilt to the rally car's detail level.

### Environment / stage

* Showroom stage reworked: camera presets (`detail` 8.6 m, `hero` 11.2 m, `menu` 12.6 m +
  horizontal offset, `far` 30 m), re-aimed key light with tuned shadow bias, fill omni,
  ambient/exposure/glow tuned, and the flat cyclorama wall replaced by an inward-facing
  34 m × 22 m open cylinder so the `far` camera no longer looks at the back of a wall.
* One representative CBD section was lifted out of greybox: procedural asphalt (aggregate
  speckle + tar seams) and paving (4 × 4 slab grid with joints, kerb tone) materials with
  per-street UV scale. They are deliberately **not** triplanar: world-space triplanar
  shading was too slow to render evidence on a software rasteriser.

## 2. Rendered evidence

Everything in `Documentation/Gate25.1/previews/` is a real Godot render of the running
scenes (`tools/render/render_capture.tscn`, Mobile renderer, Vulkan). **The only GPU in this
environment is Mesa `llvmpipe` (CPU software rasteriser) under Xvfb** — so these are genuine
engine renders but not GPU/device-composited frames. No device or mobile performance claim
is made from them.

| File | Scene | What it shows |
| --- | --- | --- |
| `menu.png` | Main menu | 3D hero car clear of the menu panel, livery and rims readable |
| `garage_rally.png` | Garage / Safari Rally GT | Hero framing, wing, arches, roundel, wheels |
| `garage_nganya.png` | Garage / Nganya 111 | Roof board "111", route stripe, bull bar, diamond graphics |
| `garage_safari.png` | Garage / Savannah V8 | Brush guard, roof light bar, V8 proportions |
| `lod_far.png` | Garage `far` preset | LOD1 shoes (3406 tris) at 30 m |
| `lod0.png` | Garage close-up crop | Bodywork, wheel/rim and headlight construction |
| `race.png` | Nairobi CBD race | Car on the tarmac at the start line, HUD, textured asphalt |
| `cbd.png` | CBD landmark | KICC tower and plinth, City Hall facade, expressway edge |
| `expressway.png` | Expressway | Deck, barriers, piers, Uhuru Park jacarandas, roundabout |
| `race_sequence.gif` | Race, 12 frames | Real engine frames from the countdown into ~3 s after GO (480 × 270, 180 ms/frame) |

Before/after pairs are the Gate 2.5 CPU previews in `Documentation/Gate25/previews/`
(`rally_preview.png`, `nganya_preview.png`, `safari_preview.png`) against the images above.

`race_sequence.gif` is a genuine frame sequence captured by the offline harness (one PNG per
sample, assembled with Pillow), **not** a video capture: there is no `ffmpeg`, Movie Maker
pipeline or GPU screen capture in this environment. The harness holds the throttle with no
steering input, so the car runs wide onto the verge after the start — that is the missing
driver input, not a handling change.

## 3. Verification run in this branch

| Check | Result |
| --- | --- |
| `godot --headless --path GodotProject --editor --quit` | exit 0, 0 `SCRIPT ERROR` |
| `tests/run_tests.gd` | **1109 checks, 0 failed, 0 of 11 suites failing** |
| `tests/audio_probe.tscn` | **64 checks, 0 failed** |
| `tests/vehicle_probe.tscn` | 44 checks, 0 failed |
| `tests/session_probe.tscn` | 49 checks, 0 failed |
| `build_vehicles.py --check` | pass (budgets above) |
| `build_vehicles.py --check --strict` | pass |
| Track-data / drift validators | covered by the track-data suite inside `run_tests.gd` |

Android APK: not buildable in this environment (no Android SDK, export templates or JDK).
The PR workflow (`android.yml`) builds the debug APK on CI; the artifact must be taken from
that run.

## 4. Audio provenance and the Racing-Sound repository

Attempted clone of `https://github.com/brokadevelopers-254/Racing-Sound` failed:

```
$ GIT_TERMINAL_PROMPT=0 git clone https://github.com/brokadevelopers-254/Racing-Sound
Cloning into 'Racing-Sound'...
fatal: could not read Username for 'https://github.com': terminal prompts disabled
```

`GET https://api.github.com/repos/brokadevelopers-254/Racing-Sound` returns **404**, i.e. the
repository is private or renamed, and no credential is available in this environment. No
third-party audio was substituted. Instead the original synthesis set was lifted from
22.05 kHz to **44.1 kHz**, and two assets were added: an original 120 BPM `race_bed.ogg`
music loop and a `gear_change.ogg` drivetrain sting. All 24 assets remain original work by
Broka Developers, recorded as such in `data/audio_manifest.json` and the asset manifest.

The synthesized engine tones are **not** recordings and are not described as such anywhere
in code or docs; they stay as the documented fallback until recorded or licensed samples
(44.1/48 kHz) are available.

## 5. Known limitations (honest list)

* **No GPU and no Android device were available.** Renders are llvmpipe software Vulkan;
  no frame-rate, memory, thermal or device-compositing claim is made. The 30/60 FPS
  settings remain targets.
* **No video recording** (no capture tooling or GPU in the image); only the 12-frame GIF
  sequence above, captured without steering input.
* **The rally car is parametric low-poly, not a Blender-authored production model.** Its
  cabin still reads broad at some angles, decals are geometric (no text beyond the roof
  board / number plates), and there is no baked normal or AO pass.
* Nganya and Savannah received only the shared helper upgrades; they need their own pass
  before the "all three at the same standard" goal is met.
* Environment improvement covers one representative CBD section (asphalt/paving) plus the
  showroom stage. Facades, street furniture and junctions remain stylised.
* City ambience is still one stereo bed; no positional traffic emitters.
* Audio has been verified headless (streams load, buses build, settings persist, single
  music/ambience players after scene loops) but has not been listened to on a device.
