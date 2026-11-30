# Gate 2.5 — Visual art direction

Target: premium stylized realism, mobile-first, unmistakably Nairobi.
Renderer: Godot 4.7.2 **Mobile**, landscape, 30 FPS baseline / 60 FPS target.
No engine change. No Unreal-only concepts (no Nanite/Lumen/Niagara equivalents claimed).

The rule for every decision below: silhouette, contrast and colour carry the look; polygon
count is a budget, never a goal.

## 1. Palette

| Role | Colour | Use |
| --- | --- | --- |
| Asphalt | `#2b2c2e`–`#34363a`, roughness 0.85–0.95 | Road slabs, rough albedo noise, no specular sheen |
| Concrete / pavement | `#8b8b86` warm grey | Kerbs, pavements, plinths, parapets |
| Nairobi sun | `#ffd9b0` at 1.6 energy, low angle | Key light; warm bounce off facades |
| Sky | zenith `#2454ad`, horizon `#edc28f` | Hazy late-afternoon Nairobi, dust in the air |
| Foliage | `#2f5a33` jacaranda canopy, `#3f6b3a` palms | Saturated but desaturated by distance fog |
| Traffic accent | `#ff6a14` (signal amber), `#e8e8e3` (white paint) | Lane paint, signal heads, UI accent |
| UI ink | `#f4f6f8` on `#14181c` at 82 % | HUD/menu type, panels |
| UI cool | `#38bdf8` | Nitro, drift combo |
| UI good | `#34d399` | Best lap, positive states |

Matatu liveries stay high-chroma (amber/teal/purple) because that is the authentic Nairobi
street signal; nothing else in the frame is allowed to compete with them.

## 2. Time of day

* **Daytime racing (shipped default).** Warm low sun, 0.0021 fog density for aerial
  perspective, glow enabled at 0.35 with a 1.05 HDR threshold so only lamps and signals bloom.
  Sky has a warm horizon band and a saturated zenith; shadows are long and soft.
* **Night racing.** Not shipped in this pass. The lighting rig is a single directional sun plus
  emissive materials, so a night preset is a `WorldEnvironment` swap (dark zenith, sun energy
  ~0.15, blue ambient, higher glow), and the emissive street-lamp/signal materials already
  exist. Documented as a follow-up, not claimed as done.
* **Wet road.** Not shipped. The tarmac material keeps a roughness channel that a wet preset
  can lower; there is no puddle decal, reflection probe or rain particle system yet.

## 3. Vehicles

Three silhouettes that read differently at 200 m:

| Car | Silhouette | Signature elements | Palette |
| --- | --- | --- | --- |
| Safari Rally GT | Low, wide coupe, fastback | Splitter, rear wing, side mirrors, twin exhausts, wide arches | Orange `#ea580c` factory / white / midnight |
| Nganya 111 Turbo | Tall boxy minibus with a slight nose | Bull bar, roof route board (`route_board` marker), side livery band, tall glass, custom wheels | Amber `#f59e0b` / teal / purple |
| Savannah V8 Cruiser | Upright SUV, long bonnet, high beltline | Brush guard, roof light bar, side steps, big tyres | Green `#059669` / graphite / ivory |

Materials are separated by name so paint can be retinted at runtime without re-authoring:
`paint`, `paint_accent`, `glass`, `lamp_head`, `lamp_tail`, `tyre`, `rim`, `trim`, `interior`.
Glass is dark-tinted with a slight roughness so the cabin reads through it. Lamps are emissive
so brake lights survive the glow pass.

Scale contract: metres, +X right, +Y up, −Z forward, origin on the ground between the axles,
wheels as `wheel_FL/FR/RL/RR` pivots. Wheel radius 0.36–0.40 m, track half-width 0.80–0.90 m.
LOD0 ≈ 4.3–4.8 k tris per car, LOD1 ≈ 2.3–2.8 k, LOD2 ≈ 1.5–2.2 k.

## 4. Showroom

Studio look, not a garage prop set: dark cyclorama, one warm key with shadows, one cool rim
spot, a soft omni fill, a polished turntable disc with an emissive accent ring. The camera
orbits slowly (22–28 °/s) on a 6.6 m radius, 1.9 m lift, looking at 1.1 m. Background is a
near-black vertical gradient so the car is the brightest object in frame. Left panel is a
fixed 452 px information column over a dark scrim; it survives every landscape aspect ratio
because it never grows.

## 5. Main menu

The hero car is the live 3D asset on the same showroom stage, slightly further out and lit
warmer, with a slow cinematic orbit. Typography is a heavy display face for "NAIROBI RACING"
over a muted caption line; buttons are wide, left-aligned, 52–58 px tall. A thin amber band
across the top edge and a "BROKA DEVELOPERS PRESENTS" kicker set the tone. The left scrim
keeps text legible if a bright part of the stage drifts behind it.

## 6. HUD

* Speed: 64 px display numeral + small caps unit, with a 150×7 px tachometer strip that runs
  amber → red near the limiter.
* Gear: large amber chip to the right of the speed block (existing label, restyled).
* Lap and time: small caps captions above 26 px values, top centre.
* Nitro: a 12 px tall horizontal bar with an emissive fill and a "NITRO READY" flash.
* Drift: a low-opacity panel that fades in only while drifting, score in cool blue, combo
  multiplier attached, banked-score popup in amber.
* Controls keep their existing geometry: analogue steering pad, accelerator, brake, drift and
  nitro at ≥ 88 px, pause ≥ 44 px, safe-area insets respected. Nothing shrank for looks.

## 7. City

Road hierarchy (authoritative data, unchanged): 26 m artery (Uhuru Highway), 20–24 m avenues,
18 m streets. Each street is built as separate thin slabs — tarmac at y ≈ 0.02, pavement and
kerb raised above it — so wheels no longer sink and lanes read from the driver's seat. Lane
dashes, edge lines, median paint, drains, crosswalks and signals are geometry, not textures.

Buildings are procedural towers with a real base: retail band, cornice, setbacks, rooftop
plant, antenna, and a facade atlas (office grid / stone / shopfront / glass curtain) generated
as `ImageTexture` with per-building UV scale so no two neighbours tile identically. Heights
scale with distance from the artery.

Landmarks are silhouette-first: KICC's cylinder-and-podium, Times Tower's tapered shaft,
Parliament's long colonnade, Nyayo's bowl, the Railway Station's canopy, Afya Centre's slab,
Jamia Mosque's minarets, Uhuru Park's monument and the Archives' arcade.

Street furniture is instanced through `MultiMesh` groups (lamps, signals, palms, jacarandas,
bollards, dashes) so density costs draw calls, not nodes.

The expressway is a viaduct with ~9.2 m soffit clearance and a lit underside, which removes
the "dark obstruction" band across the old gameplay screenshot.
