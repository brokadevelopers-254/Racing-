# Gate 2.6.1 — Art direction

Target: a **stylized, recognisable Nairobi** at console-quality presentation on a
mobile budget. Not photorealism, and deliberately not generic low-poly.

## Identity pillars

1. **A real skyline.** KICC's drum and mushroom crown, Times Tower's tapered
   glass slab, Parliament's clock tower and dome, and Nyayo's bowl are placed at
   their authoritative coordinates and read from the road.
2. **A city that touches the street.** Continuous street walls, shopfronts,
   awnings, kerbs, drains, signals, matatu stops and street trees; the player
   should never see a building floating on empty ground inside the CBD.
3. **Nairobi colour.** Warm sandstone, cream and terracotta beside blue-grey
   office glass, with jacaranda lilac, controlled road paint and amber signage.
4. **Golden-hour calm.** A warm low key light, a cool sky fill, soft shadows and
   light haze; the road is always the clearest, brightest surface in frame.

## Palette

| Role | Colour | Hex |
| --- | --- | --- |
| Sandstone wall | warm stone | `#C9B79A` |
| Cream wall | pale stone | `#DED3BE` |
| Terracotta | retail / older stock | `#B4705A` |
| Office wall | blue-grey | `#9AA6AE` |
| Curtain glass | cool blue-grey | `#567589` |
| Window glass | cool dielectric | `#4C6679` |
| Stone trim | pale limestone | `#C9C2B2` |
| Asphalt | warm charcoal | `#3A3A39` |
| Pavement | warm grey | `#8A857C` |
| Lawn | desaturated green | `#556B45` |
| Jacaranda | lilac | `#9C7BC4` |
| Sign / identity | amber | `#F28C1E` |
| UI cyan | electric | `#24D3FF` |

Walls use procedural plaster textures at 128 px, tiled 2.4 × 1.8 m, so a phone
sees surface grain without a 2K texture budget.

## Architectural grammar

Six families, all built by `NairobiKit` and merged per material family:

| Family | Silhouette | Distinguishing detail |
| --- | --- | --- |
| Glass office | Straight curtain-wall slab | Fine mullions, slab edge every floor, metal corner fins, roof plant |
| Commercial tower | Podium + two stepped shaft tiers | Stone piers, spandrel bands, sills, lit crown band on alternate blocks |
| Older commercial | Mid-rise stone block | Heavy cornice, fascia sign over the shopfront, stone corner pilasters on some |
| Colonial / civic | Arcade at street level | Stone columns, recessed arcade wall, hipped tile roof, cupola-scale detail |
| Retail | Low street-facing block | Continuous shopfront, coloured awnings, rooftop billboard |
| Residential mid-rise | Simple slab | Balconies on some blocks, varied floor height, roof tanks |

Variation is now structural, not cosmetic:

- **Storey height** 3.2–3.8 m on commercial, 3.45–4.05 m on towers, 3.1–3.35 m on
  residential; bay width 2.45–3.3 m. Neighbouring buildings therefore show
  different window proportions.
- **Crown treatment** alternates between a lit band, a plain parapet and roof
  plant.
- **Street frontage** alternates between a fascia sign, a billboard and a plain
  cornice; awnings cycle teal / rust / amber / cream.
- **Corner pilasters** appear on roughly a quarter of commercial blocks.

## Landmarks

| Landmark | Shape read | Kept at |
| --- | --- | --- |
| KICC | Cylindrical terracotta drum, ribbed shaft, mushroom crown, podium | (-18, 10) |
| Times Tower | Tapered glass slab, vertical fins, gold crown | (-22, 80) |
| Parliament | Stone wings, clock tower, central dome | (-58, 10) |
| Uhuru Park | Lawns, walkways, lake, monument, jacaranda/monument plaza | (-146, 18) |
| Nyayo Stadium | Stepped bowl, pitch, floodlights | (-158, 256) |
| Railway Station | Long low brick volume, clock, platform canopy | (68, 156) |
| Afya Centre | Glazed cylinder, vertical fins, flared crown | (162, 86) |
| Jamia Mosque | Silver dome, minarets | (14, -95) |
| Archives | Stone block, arched windows, tiled roof | (82, -12) |
| UoN Towers | Twin glass shafts | (-28, -215) |

Landmark coordinates are never adjusted to improve a render. Cameras move.

## Street-level Nairobi

- Asphalt with lane dashes, edge lines, stop bars and zebra crossings.
- Kerbs, drains, sidewalks, bollards, bus stops, traffic signals, street name
  signs and tall street lamps.
- Palms along Kenyatta Avenue, jacarandas in the park and at block corners,
  hedge and flower beds in Uhuru Park.
- Matatu stop structures and abstract shop signage; no third-party logos.
- The expressway is a complete viaduct: deck, twin girders, cross girders,
  parapets, light barrier panels, lamps, tapered piers, and warm soffit washes.

## Lighting

One preset ships: `golden_hour`.

| Property | Value |
| --- | --- |
| Sun rotation | (-0.66, -1.02, 0) |
| Sun colour / energy | warm `#FFD4A3` / 1.75 |
| Angular diameter | 1.35° (soft shadow edges) |
| Ambient | sky-sourced, cool `#A3B3D6`, 0.88 |
| Tonemap | Filmic, exposure 1.0 |
| Glow | 0.26 intensity, 0.04 bloom |
| Fog | warm haze, density 0.00085, aerial 0.30 |
| Shadow distance | 170 m, bias 0.05 / normal 1.8 |

The expressway underside is lifted with emissive soffit strips plus unshadowed
omni washes; it is never a black band. Window glass is a dielectric (no
metalness) because metallic glass without reflection probes renders black on the
Mobile path. Glazing does not cast shadows, avoiding diagonal acne on every pane.

## What the mobile budget does not allow

- No GI, SSR, SSAO or real-time reflection probes.
- No per-building unique materials: 34 merged building meshes carry the CBD.
- No volumetric shafts, lens dirt or motion-blurred lighting.
- Shadows are one directional atlas; softness comes from angular diameter.
- Distant blocks are unshadowed MultiMesh silhouettes.
