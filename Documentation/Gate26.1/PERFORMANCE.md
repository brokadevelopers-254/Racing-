# Gate 2.6.1 — Performance

## What is actually measured

There is no GPU or Android device in this environment, so this document
**does not report frame time, FPS or thermals**. Fabricating a number from a
llvmpipe software render would be worthless. What is measured is the structure
the generator produces — meshes, triangles, instances, materials and lights —
which is what determines the draw-call and vertex budget on a phone.

```
godot --headless --path GodotProject --script res://tools/world_stats.gd
```

High quality profile, `nairobi_track.json`, measured on this build:

| Metric | Value |
| --- | --- |
| Merged building meshes (`kit_meshes`) | 34 |
| Building triangles | 126,248 |
| City blocks built / skipped | 11 / 9 |
| Street-wall infill buildings | 64 |
| Instanced furniture groups | 26 |
| Instanced plot sheds / roofs | 85 / 85 |
| Distant skyline instances | 112 |
| Geometry nodes (mesh + MultiMesh) | 763 |
| MultiMesh instances (total) | 2,847 |
| Distinct material overrides | 173 |
| Lights in the generated city | 13 (all unshadowed omni washes) |

The generated city currently holds 8 streets, 20 city blocks, 10 landmarks,
7 checkpoints and 7 expressway piers — the data contract, unchanged. The
numbers above are printed by `world_stats.gd` on the final build; reproduce
them with the command shown rather than trusting this table alone.

## Budget strategies

**Batching, not draw-call explosion.** All buildings are merged per material
family by `NairobiKit`, so roughly a hundred structures render as 34 meshes.
Street furniture, plot fabric and the distant ring are `MultiMeshInstance3D`:
2,835 copies in a few dozen draw calls.

**Per-family materials.** 173 distinct material overrides includes props,
markings and signage; buildings themselves share six family materials plus
trim. No per-building unique material is created, so a building can be merged
and no material is unique to a single mesh.

**MultiMesh for the new density.** The two additions in this gate are
deliberately instanced:

- `PlotFill/Sheds` + `PlotFill/ShedRoofs` — 85 workshop volumes and their roofs,
  two MultiMeshes.
- `DistantCity/DistantBlocks` — 112 unshaded silhouettes past the playable
  ground, one MultiMesh. They never cast shadows, use an unshaded material so the
  low sun cannot blow them into a white wall, and sit 400–590 m out.

**Street-wall depth via geometry, not skinning.** Infill is two rows of static,
merged boxes (64 buildings instead of 28). The second row is taller, which is
what gives the skyline depth in `renders/06_aerial.png`, and it costs vertices
rather than draw calls.

**Lighting.** One directional sun with a single shadow atlas — 512 / 1024 /
2048 px for Low / Medium / High — plus 13 non-shadowed omni "washes" (range
24 m, attenuation 1.4) mounted under the expressway every 34 m. They exist
because an unlit soffit read as a black tunnel; they add no shadow maps and are
tuned to only affect the carriageway below the deck. This is the one real cost
added by the underpass fix, and the first thing to reduce if a device profile
says so (halving them to every 68 m keeps the read at 7 lights).

**Expressway detail.** 14 emissive soffit strips (was 10) at energy 2.6 and
slimmer 16-sided piers. Both are static geometry/emissive, no extra passes.

## Quality profiles (unchanged contract)

| Profile | Prop draw distance | Prop shadows | Shadow atlas | MSAA | 3D scale | LOD threshold |
| --- | --- | --- | --- | --- | --- | --- |
| Low | 140 m | off | 512 | off | 0.80 | 3.0 |
| Medium | 220 m | on | 1024 | 2× | 1.00 | 1.5 |
| High | 320 m | on | 2048 | 4× + FXAA | 1.00 | 1.0 |

`rendering_method.mobile` stays `"mobile"`; no profile switches the renderer.
Low keeps every material and the colour grade — only shadow quality, resolution
scale and LOD change — so the city still reads as the same place.

## Verification

The world suite asserts the structural properties that protect the budget:

- furniture is instanced (`>= 16` MultiMesh groups, `> 500` instances);
- plot fabric is instanced (`> 20` sheds) and the horizon has `>= 100` blocks;
- the expressway carries at least 8 omni washes and a dedicated light glass
  barrier;
- each quality profile propagates its distance and shadow flag to props;
- generation never rewrites landmarks or checkpoints.

`tests/test_interface.gd` additionally guards the HUD structure and that the
theme's fonts load, so no fallback font silently returns.

## What still must be measured on hardware

1. Frame time on a mid-range Android GPU at 1080p with High, Medium and Low, in
   the CBD, under the expressway and in the park.
2. The real cost of the 13 omni washes with Godot's per-object light limit in
   the underpass (if objects clip to 8 lights, reduce to 7).
3. Shadow atlas quality on Low under the deck.
4. Thermal behaviour over a 3-lap race.

The `android-apk.yml` workflow builds the APK on a runner with the export
templates; a device profile from that APK is the next milestone's input. Until
then, no FPS claim is made anywhere in this documentation.
