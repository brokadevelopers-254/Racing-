# Gate 2.6.1 — Visual acceptance

## Method

Every image in `renders/` is a real frame captured from the running project by
`tools/render/render_capture.gd`, on the Godot 4.7.2 **Mobile** renderer with
`llvmpipe` (Mesa software Vulkan) under Xvfb, at 960×540 (drive strip 640×360).
No image was composited, retouched, upscaled or generated. The `before/` frames
use the same harness on the Gate 2.6 build.

These are software renders: they prove composition, silhouette, colour and
layout. They prove nothing about mobile frame rate.

## Shots and verdicts

| Shot | Must prove | Verdict |
| --- | --- | --- |
| `01_hud.png` | The racing HUD is modern, bright and readable at a glance | **Pass** — speed card is the dominant element, race card separate, cyan nitro rail and dark-glass touch discs all legible over tarmac |
| `02_menu.png` | Menu shares the HUD language; no hard-edged shade block | **Pass** — amber CTA, gradient shade, type hierarchy; previous hard edge gone |
| `03_garage.png` | Garage uses the same card/type language and live 3D stage | **Pass** — amber CTA now applies (earlier `%StatsCaption` crash fixed), stat rails and paint swatches read |
| `04_underpass.png` | The expressway composes without blocking or oppressing the road | **Pass** — light concrete viaduct, lit soffit, slender set-back piers, carriageway underneath is the brightest surface |
| `05_underpass_close.png` | The underside is not a black void | **Pass** — soffit strips and unshadowed washes keep the road under the deck readable |
| `06_aerial.png` | Density and skyline depth, park as deliberate void | **Pass with deviation** — see below |
| `07_kicc.png` | KICC drum + mushroom crown read from the road | **Pass** — terracotta drum, glazing bands, ribs and crown are legible |
| `08_times.png` | Times Tower's tapered slab reads in the skyline | **Pass after reframe** — first camera stood inside the new infill |
| `09_parliament.png` | Parliament's clock tower and dome read | **Pass after reframe + clock faces** — dials added so the tower is not a blank slab |
| `10_park.png` | Uhuru Park is a deliberate green void beside the viaduct | **Pass** — monument, lawns and expressway read together |
| `11_intersection.png` | Street grid, roundabout and expressway are one place | **Pass** — junction, palms, signals and viaduct share a frame |
| `12_facade.png` | Facades vary and touch the street | **Pass after reframe** |
| `13_road.png` | Street-level Nairobi at eye height | **Pass** — continuous street walls, varied window bays and storey heights, green median, landmarks on the axis |
| `14_panorama.png` | Whole CBD reads as one cohesive city | **Pass with deviation** |
| `15_nyayo.png` | Nyayo Stadium's bowl reads | **Pass** — stepped tiers and pitch; the bowl is legible from above |
| `16_afya.png` | Afya Centre's glazed cylinder is distinct | **Pass** — fins, gold band and flared crown |
| `17_drive.gif` | The city holds up in motion under accelerate + steer | **Pass** — see gameplay note below |

## Deviations accepted

1. **Plot-fabric workshops and the distant ring are stylised.** They are
   untextured, unshadowed volumes. They were muted and pushed further out during
   this review because near-white boxes read as cardboard on the horizon; they
   are now cool grey silhouettes. They still do not carry window detail — that is
   deliberate at their distance, and it is the mobile budget.
2. **Nyayo's interior** is a coarse bowl: tiers, pitch and floodlights only. From
   inside the bowl the concrete bands dominate, and the "pitch" reads olive
   rather than turf green. Accepted: the landmark is seen from the road, not
   from inside.
3. **Uhuru Park** is a flat lawn plane with paths and a monument. The lawn edge
   against the city is a hard boundary; there is no graded kerb transition.
4. **The HUD capture is a desktop frame.** Touch controls are drawn (and their
   layout and multitouch ownership are covered by `tests/test_interface.gd` and
   the existing input tests), but no finger is on the glass, so the discs show
   their resting state.
5. **Golden hour** is the only shipping preset. No night or midday pass exists
   for this gate.

## Defects found in review and fixed

These were caught by looking at the renders, not by the tests:

| Defect | Fix |
| --- | --- |
| `12_facade` camera stood inside KICC's drum (blank magenta-blue wall) | Camera moved onto the street axis; re-rendered |
| `09_parliament` camera cropped the tower; tower was a featureless slab | Camera pulled back and up; four clock dials added to the tower |
| `08_times` camera sat inside the new two-row infill | Camera moved west and raised; re-rendered |
| Plot sheds glowed pale on a rigid 40×34 m grid | Muted corrugated greys/rust, smaller footprints, per-cell jitter |
| Distant ring read as white tombstones along the horizon | Cool desaturated tones, radius 400–590 m, lower heights |
| Touch discs disappeared over dark tarmac even at 0.64 fill | Lighter white rim on every disc, stronger steering pad ring |
| Touch controls were laid out completely off-screen in any window smaller than the desktop — `get_display_safe_area()` is in screen pixels, so the harness's 960×540 window placed the steering pad at y = 1657 | Safe-area rect is now intersected with the view and only trusted when it is a sane subset; HUD re-rendered with the discs on screen |
| Garage caption exposed `vehicle_configs.json` to the player | Caption is now `PERFORMANCE` |
| Race scene appeared to hang during capture | Not a project bug: llvmpipe stalls on 512×288. Fixed by capturing at 640×360/960×540 |

## Gameplay evidence

`17_drive.gif` is assembled from four frames sampled out of one real driven
run: the harness holds `accelerate` and `steer_right` through an actual gameplay
capture at `--warp=3`, so the car pulls away, reaches the expressway and turns.
The frames show the car accelerating from the spawn, the chase camera following
under the viaduct, and the turn beginning. The HUD is hidden so the world is
readable; the HUD state is shown separately in `01_hud.png`. Throttle and
steering are the game's own input actions, not a camera orbit, and every frame
is a real frame of that run.

Limitation: software rasterisation at llvmpipe takes ~2 minutes per frame, so
this is a sampled sequence (every few physics frames), not a continuous video.
The capture was stopped before the car left the circuit onto the park grass, so
the evidence stays on the racing surface.

## Not verified

- Frame rate, thermals and touch latency on a phone: no device was available.
- Real multitouch on glass: covered by the layout/multitouch tests only.
- Android export/build: requires SDK, JDK and templates; left to
  `android-apk.yml`.
- Colour on a real display panel: these renders are software output, and the
  accepted contrast was judged from them.
