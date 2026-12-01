# Gate 2.6.1 — Nairobi identity and interface

This milestone makes the Nairobi CBD read as *Nairobi*, fixes the expressway
underpass composition, breaks up the repeated facade wallpaper, and replaces the
gloomy HUD, menu and garage with one modern motorsport interface.

Nothing in the gameplay contract moved: `nairobi_track.json` coordinates, the
spawn at `(-168, -50.5, heading π/2)`, the seven checkpoints, the 1326.3 m
circuit, lane direction, handling/nitro/drift tuning, pause/resume, scene
routing, audio, save schema, `com.nairobiracing.game` and `CityGenerator.generate(track)` are all
unchanged. The tests assert the track data is not rewritten during generation.

Branch: `gate2.6.1/nairobi-identity-ui`, based on the pushed Gate 2.6 branch
because `origin/main` still predates Gate 2.6.

## What changed

### World

- **Expressway / underpass** — lighter warm concrete for deck, girders and
  soffit; a dedicated light `glass_barrier` noise panel instead of the dark
  curtain glass; slimmer tapered piers with base plinths and vertical reveals;
  brighter emissive soffit strips and nine unshadowed warm omni washes under the
  deck, so the carriageway never collapses into a black tunnel. Piers stay
  outside the racing line and the 7.9 m soffit clearance is unchanged.
- **Facades** — storey height, bay width, crown treatment, street-front
  treatment, awnings and corner pilasters vary per building and per family, so
  neighbouring blocks no longer share one window grid.
- **Density** — two-row street-wall infill (64 buildings), 80 instanced workshop
  sheds on open plots, and a 110-block instanced distant skyline ring so the
  city meets the fog instead of ending on a flat plane.
- Landmark silhouettes (KICC drum and mushroom crown, Times Tower tapered slab,
  Parliament clock tower and dome, Nyayo bowl, Afya cylinder) are untouched in
  position and built from the same kit.

### Interface

- New theme (`ui_theme.gd`): charcoal glass cards, electric-cyan telemetry,
  amber identity, lime ready states, bundled OFL Rajdhani + Barlow.
- `race_hud.tscn` rebuilt: speed card with gear and tach, separate race card,
  circular pause, cyan nitro rail with ticks, drift card, results card.
- `mobile_controls.gd`: dark glass discs with per-action colour and vector
  glyphs (steering chevrons), same layout maths and multitouch handling.
- `pause_menu.tscn`, `main_menu.tscn`, `garage.gd` share the same card, type and
  accent language, over the existing live 3D vehicle stage.

## Evidence

| Folder | Contents |
| --- | --- |
| `before/` | Real renders of the Gate 2.6 build — the "before" side |
| `renders/` | Real renders of this build — the "after" side |
| `renders/17_drive.gif` | Eight frames of an actual driven run (accelerate + steer) |
| `mockups/` | AI concept boards used for mood only (never shipped as assets) |

Every image in `renders/` is software-rendered by the Godot 4.7.2 Mobile
renderer on llvmpipe under Xvfb at 960×540 (the drive strip is 640×360). These
are **not** GPU or phone captures and no frame rate is claimed from them. See
`VISUAL_ACCEPTANCE.md` for what each frame is judged against, and
`PERFORMANCE.md` for what was and was not measured.

## Reading order

1. `DESIGN_APPROVAL.md` — approved target and what is concept-only.
2. `ART_DIRECTION.md` — palette, architectural grammar, lighting.
3. `UI_DESIGN.md` — interface specification.
4. `VISUAL_ACCEPTANCE.md` — render-by-render verdicts and accepted deviations.
5. `PERFORMANCE.md` — structural budget and the honest limits of the evidence.

## Reproducing

```bash
# 1. Project imports and opens cleanly
godot --headless --editor --path GodotProject --quit

# 2. Full test suite (13 suites)
godot --headless --path GodotProject --script res://tests/run_tests.gd

# 3. Structural world report used by PERFORMANCE.md
godot --headless --path GodotProject --script res://tools/world_stats.gd

# 4. Renders (needs a display; Xvfb + llvmpipe works)
godot --path GodotProject res://tools/render/render_capture.tscn -- \
    --scene=res://scenes/tracks/nairobi_cbd.tscn --out=shot.png \
    --size=960x540 --frames=150
```

Data, vehicle and audio contract checks are unchanged from earlier gates:

```bash
godot --headless --path GodotProject res://tests/vehicle_probe.tscn
bash Tools/ci/run_probe.sh "$(command -v godot)" GodotProject res://tests/session_probe.tscn 240
node Tools/Migration/validate_godot_data.mjs
python3 Tools/AssetForge/build_vehicles.py --check --strict
python3 Tools/AssetForge/build_audio.py --check
```

`build_audio.py` needs NumPy; run it with a Python that has it. Note that it
rewrites the `.ogg` files even under `--check` (byte-identical output here), so
`git status` may show them until restored.

Note for software rendering: llvmpipe stalls on some small odd resolutions
(512×288 hangs this scene indefinitely); 640×360 and 960×540 are reliable.
That is a driver quirk, not a project fault.

## Checks run for this gate

| Check | Result |
| --- | --- |
| `godot --headless --editor --path GodotProject --quit` | clean |
| `tests/run_tests.gd` | **1390 checks, 0 failed, 0 of 13 suites failing** |
| `validate_godot_data.mjs` | **58 checks pass** |
| AssetForge vehicles `--check --strict` | pass (LOD sizes unchanged) |
| AssetForge audio `--check` | pass (24 assets, 579.7 KiB) |
| `vehicle_probe.tscn` | **44 checks, 0 failed** |
| `session_probe.tscn` | **49 checks, 0 failed** |
| `world_stats.gd` | see `PERFORMANCE.md` |

## Limitations

- No GPU or Android device was available: no on-device FPS, thermals or APK.
  The CI workflow `android-apk.yml` builds the APK on a runner with the export
  templates.
- Renders are llvmpipe software output; they prove composition, colour and
  layout, not mobile frame time.
- The PR could not be opened from this environment (no GitHub credentials); the
  branch is pushed and the compare URL is in the hand-off message.
