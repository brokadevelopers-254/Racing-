# Gate 2.6 — Nairobi CBD Art Direction

Branch: `gate2.6/nairobi-world-transformation`
Scope: visual language for the existing circuit. Track data, spawn, checkpoints,
handling, camera, audio and save contracts are unchanged.

## 1. The look we are building

A **stylized golden-hour Nairobi CBD**, read from a rally car at 90–160 km/h:

* **Readable silhouettes first.** Every block must be identifiable by outline and
  roofline before any texture detail resolves: KICC's mushroom crown, Times
  Tower's tapered slab, Parliament's dome, Nyayo's bowl, the Expressway viaduct.
* **Nairobi-specific, not generic African city.** Terracotta and sandstone
  conference volumes, cream colonial arcades, blue-grey office slabs, matatu
  colour accents on awnings and bollards, jacaranda lilac in the avenues.
* **Warm key, cool fill.** A low warm sun (~35° above the horizon) models the
  facades; the sky fills shadows with a cool blue so nothing goes to black.
* **Dry-season clarity with depth.** Light dust haze (fog density 0.00085) keeps
  the skyline layered without the beige milkiness of the old preset.
* **Everything original.** No third-party buildings, logos, textures or meshes.
  Architecture is parametric Godot geometry with procedural textures.

## 2. Street and block grammar

The CBD is an orthogonal grid. Visual rules follow the tracks rather than
replacing them:

| Rule | Implementation |
| --- | --- |
| Buildings face the nearest carriageway | `_facing_for(x, z)` in `city_generator.gd`, passed to `NairobiKit.add_building` |
| Shops, awnings and signs only on the street side | `add_storefront` + `add_roofscape` billboard, street-facing only |
| Solid base, glazed above | 4.2 m commercial base, 3.6–4.4 m retail/colonial arcade, then window bays |
| Heights step along each street | track `height` × deterministic style roll, no two neighbouring blocks identical |
| Landmarks keep authoritative footprints | landmark coordinates never move; geometry adapts to them (KICC drum ≤ 15 m radius, Nyayo bowl 30 × 19.8 m) |
| Gaps are closed with smaller street-wall infill | `_build_infill`, up to 28 deterministic slots, rejected near landmarks, park, expressway, checkpoints, spawn and carriageways |

Street furniture is instanced, never individual nodes: **26 MultiMesh groups /
2,565 instances** (dashes, bollards, lamps, banners, signals, planters, shrubs,
bins, benches, hedges, drains, palms, tree trunks and three canopy materials).

## 3. Building typologies

`NairobiKit.style_for(label, height)` picks a deterministic family:

| Height | Family | Character |
| --- | --- | --- |
| ≥ 58 m | glass / tower | curtain-wall slabs, stepped shafts, podium, roof plant |
| 34–58 m | commercial / tower | stone bands, punched windows, heavy cornices |
| 22–34 m | colonial / residential / commercial | arcades, balconies, cream or sandstone walls |
| < 22 m | retail / colonial | shopfronts, awnings, rooftop billboards, tiled hips |

Shared material families (33 merged meshes total) keep the CBD to a handful of
draw calls per material: `wall_sandstone`, `wall_cream`, `wall_bluegrey`,
`wall_terracotta`, `wall_office`, `glass_window`, `glass_curtain`, `glass_shop`,
`trim_stone`, `metal_light`, `metal_dark`, `roof_flat`, `roof_tile`, `paving`,
`concrete`, plus signage, paint and planting.

### Facade construction

`NairobiKit.add_window_wall` builds each bay with **real piers and spandrels**,
not a texture: a recessed glazing plane, vertical piers proud of it, floor bands,
stone sills and a mullion grid. Bodies are inset 0.4 m so the glazing and piers
read from outside on all four elevations, and facade normals face outward on
every side (`+Z` / `-Z` use `BACK` / `FORWARD` respectively).

Glass is a **dielectric** (metallic 0, roughness 0.28–0.30). The Mobile renderer
has no reflection probes in this project, so metallic glass rendered black; the
current values read as cool blue-grey glazing under the warm key light.

## 4. Landmark treatments

| Landmark | Data position / height | Visual treatment |
| --- | --- | --- |
| KICC | (-18, 10) / 76 m | 31 m stone plinth, terracotta conference drum with glazed ribbon, ribbed shaft with four glazing bands, inverted-cone crown, spire |
| Times Tower | (-22, 80) / 92 m | tapered glass slab with vertical fins and a lit crown band |
| Parliament | (-58, 10) / 44 m | colonnade, stone wings and central dome |
| Nyayo Stadium | (-158, 256) / 22 m | 30 × 19.8 m elliptical bowl, raked seating bands, floodlight masts |
| Railway Station | (68, 156) / 18 m | long low brick volume, clock, platform canopy |
| Afya Centre | (162, 86) / 54 m | glazed cylindrical shaft with vertical fins and a flared crown |
| Jamia Mosque | (14, -95) / 30 m | silver dome, minarets, arched base |
| Uhuru Park | (-146, 18) | lawns, paths, lake, benches, hedges, "UHURU PARK" sign, Independence monument flame |
| Archives | (82, -12) / 22 m | stone block with arched windows and a low tiled roof |
| UoN Towers | (-28, -215) / 62 m | twin glass shafts on a shared podium |

## 5. Lighting: `golden_hour`

Implemented in `scripts/world/environment_profile.gd` and applied by
`track_scene.gd` before the city is generated. The preset changes light only;
geometry is identical at every time of day.

| Parameter | Golden hour | Bright day | Sunset | Night |
| --- | --- | --- | --- | --- |
| Sun rotation (x, y) | -0.66, -1.02 | -0.95, -0.70 | -0.28, -1.35 | -0.90, 1.20 |
| Sun colour / energy | 1.00, 0.83, 0.64 / 1.85 | 1.00, 0.96, 0.90 / 1.70 | 1.00, 0.62, 0.38 / 1.60 | 0.55, 0.66, 0.92 / 0.22 |
| Sky top / horizon | 0.18, 0.37, 0.66 / 0.96, 0.78, 0.58 | 0.16, 0.38, 0.72 / 0.72, 0.82, 0.92 | 0.20, 0.22, 0.42 / 0.98, 0.55, 0.36 | 0.02, 0.03, 0.08 / 0.08, 0.10, 0.18 |
| Ambient energy | 0.72 | 0.85 | 0.50 | 0.35 |
| Exposure | 1.00 | 1.00 | 1.10 | 1.15 |
| Fog colour / density | 0.88, 0.79, 0.66 / 0.00085 | 0.80, 0.84, 0.88 / 0.00090 | 0.70, 0.48, 0.38 / 0.00140 | 0.10, 0.12, 0.18 / 0.00180 |

Tonemapping is Filmic, glow is enabled (soft bloom on lamps and sign accents),
and sun shadows fade at 0.82 of a 170 m shadow distance.

## 6. Colour discipline

* **Walls** stay in a narrow warm-neutral band (sandstone, cream, blue-grey) so
  signage, awnings and the car carry the saturation.
* **Accents** are limited to teal, rust, amber, jacaranda lilac and signal red.
* **Ground** is a dark warm grey asphalt with pale stone paving; plots get a
  1.6 m paved apron so buildings meet the street instead of floating on grass.
* **Vegetation** is deliberately non-uniform: three canopy materials (leaf,
  deep leaf, lilac) hash-selected per tree, so the avenues read as a real mix
  instead of one repeated sphere or a wall of purple.
* **No pure black.** Glass, roofs and soffits keep enough albedo to show form in
  shadow; the Expressway soffit also carries warm light strips.

## 7. What we deliberately avoid

* Unreal-style terminology or pipelines; this is Godot 4.7.2 Mobile renderer.
* Photoreal texture packs, scanned facades or third-party city assets.
* Moving landmarks, checkpoints or the racing line to improve a composition.
* Fake performance claims: none of the numbers in `PERFORMANCE.md` were
  captured on a phone GPU.
* Detail that cannot survive Low quality (140 m prop distance): the silhouette
  is carried by merged geometry, not by near-field props.
