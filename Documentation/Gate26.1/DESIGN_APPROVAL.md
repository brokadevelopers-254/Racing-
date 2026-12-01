# Gate 2.6.1 — Design approval

This milestone began with the owner's gameplay screenshots and a design pass
before implementation. This document records the approved target, what each
reference is, and what the Mobile renderer can actually deliver.

## References

| File | Type | Purpose | Status |
| --- | --- | --- | --- |
| `mockups/concept_race_corridor.jpg` | AI concept art (guidance only) | Mood, colour balance and street-level density for the CBD racing corridor | Approved as direction, **not** an asset |
| `mockups/concept_expressway.jpg` | AI concept art (guidance only) | How an underpass should compose: clear lane, set-back slender piers, warm soffit wash | Approved as direction, **not** an asset |
| `mockups/concept_kicc.jpg` | AI concept art (guidance only) | KICC silhouette and podium relationship from the road | Approved as direction, **not** an asset |
| `mockups/concept_aerial.jpg` | AI concept art (guidance only) | Skyline hierarchy, street-wall continuity, park as a deliberate void | Approved as direction, **not** an asset |
| `before/*.png` | Real Godot renders of the previous build | The "before" side of every comparison | Evidence, not direction |
| `renders/*.png` | Real Godot renders of this build | The "after" side and the actual acceptance evidence | Evidence |

The AI concept images were produced to align on mood and composition. They are
**not** game assets, not Godot renders and not proof that anything was
implemented. No concept image is used as a texture, skybox or flat backdrop in
the project. Everything visible in `renders/` is procedural geometry, procedural
materials and bundled OFL fonts rendered by the Godot Mobile renderer.

The UI was deliberately **not** generated as AI concept art: image models cannot
produce reliable type, numerals and iconography, and pasting a generated HUD into
the game would be fake. The HUD was designed directly in Godot against a written
specification (`UI_DESIGN.md`) and reviewed from real renders.

## What must be reproduced

1. A golden-hour Nairobi CBD where buildings form continuous street walls and
   the road is always the brightest, clearest read in the frame.
2. An expressway that reads as substantial infrastructure without blocking the
   racing line: light concrete, slender set-back piers, a lit soffit and warm
   pools of light on the carriageway beneath it.
3. The KICC's cylindrical drum and mushroom crown legible from street level,
   with Times Tower's tapered slab and Parliament's clock tower/dome in the same
   skyline language.
4. A dense but varied CBD: different storey heights, window bay widths and
   material families within one street, never a repeated wallpaper facade.
5. A racing HUD with a large speed readout, separate race card, cyan nitro rail,
   amber identity accents and dark-glass touch controls that stay out of the
   road's centre.
6. A menu and garage that share the same type, accent and card language as the
   HUD, over the existing live 3D vehicle stage.

## What is conceptual only

- The photographic depth of field, lens bloom and volumetric light shafts in the
  concept art.
- Crowds, moving traffic and parked cars lining the kerbs. This milestone does
  not add a traffic or pedestrian simulation.
- Any specific real-world shop names or brand liveries. Signs remain abstract
  (dark fascia + amber strip), so no third-party trademark is reproduced.
- The concept images' exact building layouts. Geometry follows
  `nairobi_track.json`, not the artwork.

## Mobile constraints accepted

- No real-time global illumination, no reflection probes that would render black
  on the mobile path, no SSAO/SSR. Shading is one directional sun + sky ambient.
- Shadows are a single directional atlas at 512/1024/2048 px for
  Low/Medium/High; softness is controlled with `light_angular_distance` rather
  than expensive PCSS.
- Windows use a cool dielectric material (no metalness) because a metallic
  material without probes goes black on the mobile renderer.
- Materials stay shared per family; buildings merge into ~34 meshes per city.
- Fonts are two bundled OFL families (Rajdhani + Barlow), not a full type system.
- The expressway underside is lifted with unshadowed omni "wash" lights and
  emissive strips, not baked lightmaps.

## Approval log

- Baseline reproduced from the previous build: spawn chase, HUD, underpass side
  profile, KICC and aerial (`before/`).
- Direction approved against the four concept boards above.
- Every "after" render is compared against the reference intent in
  `VISUAL_ACCEPTANCE.md`, including the deviations that were accepted.
