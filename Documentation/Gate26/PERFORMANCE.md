# Gate 2.6 — World Performance Notes

Branch: `gate2.6/nairobi-world-transformation`
Renderer: Godot 4.7.2, **Mobile** rendering method, Android-first.
All numbers below are **structural counts** taken from a headless run of
`CityGenerator.generate(nairobi_track.json)`. They are not FPS measurements.

## 1. How the CBD is drawn

| Layer | Structure | Count |
| --- | --- | --- |
| Architecture | one `ArrayMesh` per material family, merged from every block, infill building and landmark (`NairobiKit.flush`) | **33 meshes** |
| Street furniture / vegetation | one `MultiMeshInstance3D` per prop type | **26 groups, 2,565 instances** |
| Streets | per-street road, pavement, kerb and drain meshes plus painted markings | ~5 nodes per street, 8 streets |
| Expressway | deck, soffit, twin girders, cross girders, parapets, barriers, lamps, piers | 1 group |
| Ground | one 1.2 km ground plane with a procedural urban texture | 1 mesh |

There is **no per-building `MeshInstance3D`**: 39 street buildings (11 authoritative
blocks + 28 infill) and 10 landmarks all commit into the 33 material meshes. This is
what keeps the CBD affordable on a phone: the draw-call count tracks the number of
material families, not the number of buildings.

## 2. Geometry budget

Measured with the shipped track data:

| Metric | Value | Budget |
| --- | --- | --- |
| Building + landmark triangles | **78,844** | ≤ 120,000 |
| Kit material meshes | 33 | ≤ 40 |
| Distinct building materials | 33 | ≤ 40 |
| Street furniture instances | 2,565 | ≤ 4,096 per group |
| City blocks built / skipped | 11 / 9 | 20 total (9 overlap landmarks) |
| Landmarks built | 10 | 10 |
| Street-wall infill | 28 | ≤ 28 |

The heaviest material family is `trim_stone` (20,298 tris), then `wall_cream`
(11,568) and `wall_sandstone` (11,496). Glazing is cheap because a window is a
single recessed quad in a merged mesh; the cost sits in piers, bands and cornices,
which are shared boxes.

## 3. Quality profiles

`GraphicsProfile` sets `CityGenerator.set_quality(view_distance, shadows)` before
generation. The generator itself does not read graphics settings, so a test or a
tools probe can build any profile deterministically.

| Profile | Prop draw distance | Prop shadows | Effect on the world |
| --- | --- | --- | --- |
| Low | 140 m | off | furniture and canopies fade out early; merged architecture still full detail |
| Medium | 220 m | on | default phone target; shadows on furniture and trees |
| High | 320 m (horizon) | on | all street furniture resident, no range cull |

The merged building shells are **never** distance-culled by quality: they are the
silhouette of the city, and removing them would empty the horizon. Only instanced
props and their shadows scale.

## 4. Material strategy

* **No reflection probes, no metallic glass.** On the Mobile path metallic surfaces
  without a probe render black. Glass, roofs and soffits are dielectric materials
  with albedo and roughness doing the work.
* **Procedural textures only.** Plaster, pavement and roof textures are generated
  once per material family at 128–256 px with mipmaps and anisotropic filtering;
  there are no image files to stream and no texture memory spikes per building.
* **Texture scale is per material**, not per object (`TILE_WALL`, `TILE_TRIM`,
  `TILE_PAVE`, `TILE_ROOF`), so a merged mesh keeps consistent world-space detail.

## 5. What was not measured

* **No GPU or device frame times.** No phone was available in this environment;
  the preview renders were produced by Mesa `llvmpipe` (CPU Vulkan) under Xvfb.
  Those frames took ~2–3 minutes each at 960×540, which says nothing about phone
  performance and is not reported as a speed measurement.
* **No memory profiling.** The merged-mesh design reduces draw calls and node
  count, but VRAM/RAM headroom on a specific Android GPU was not instrumented.
* **No thermal or battery data.**

The next honest performance step is a profiler capture on a physical Android
device with the debug APK from CI, using the in-game quality selector to compare
Low / Medium / High on the same straight.

## 6. Reproducing the counts

```bash
godot --headless --path GodotProject --script res://tests/run_tests.gd
```

`tests/test_world_environment.gd` asserts the triangle floor (> 30,000), the
material/mesh ceiling (≤ 40), the instancing floor (> 500 instances, ≥ 16 groups),
per-profile draw distances and shadow flags, deterministic regeneration, and
clean freeing of a generated city. `environment_stats()` is the single source for
the numbers above, so the documentation cannot drift from the code silently.
