# Gate 2.6.1 — Interface design

The previous HUD was dark, sparse and set in the engine's fallback font. This
milestone replaces the visual language while keeping every gameplay signal, input
owner and test hook intact.

## Design language

Modern motorsport broadcast: flat charcoal glass cards, one strong accent per
information group, oversized numerals, thin rails instead of chrome.

- **Charcoal** `#0B1220` @ 78 % — cards only, never the whole screen.
- **White** `#F5FAFF` — primary values.
- **Silver** `#A9B4C2` — captions and secondary units.
- **Electric cyan** `#24D3FF` — nitro, focus, neutral status, panel outline.
- **Amber** `#FF7A1F` — Nairobi Racing identity, gear and the primary action.
- **Lime** `#7DFFB0` — ready/positive states (nitro ready, clean drift).
- **Red** `#FF4F47` — brake, warnings, lost drift.

Rules that keep it readable at 200 km/h:

1. The speed numeral is the largest single element on screen and lives in its
   own card with a 5 px amber rule.
2. Lap and race time share a separate card at the top centre-right; they are
   never mixed with telemetry.
3. Nitro is one cyan rail at the bottom centre with a tick ruler; it turns lime
   when full, white while boosting.
4. Drift score is a right-edge card that only fades in while sliding, so it
   never covers the road.
5. Touch controls are dark glass discs with a coloured rim and vector glyphs;
   the road centre stays empty.

## Typography

| Role | Font | Licence | Use |
| --- | --- | --- | --- |
| Display / numerals | Rajdhani Bold, SemiBold, Medium | SIL OFL 1.1 (`assets/fonts/OFL-Rajdhani.txt`) | Speed, gear, lap, countdown, titles |
| Body / captions | Barlow Regular, Medium, SemiBold | SIL OFL 1.1 (`assets/fonts/OFL-Barlow.txt`) | Results, options, descriptions, captions |

Both families are bundled in `GodotProject/assets/fonts` (≈1.5 MB total) and
loaded through `preload` in `UiTheme`. No runtime download, no engine fallback.

## Race HUD specification

| Element | Node | Placement | Size / type | States |
| --- | --- | --- | --- | --- |
| Speed | `SpeedLabel` | Top-left card | 84 px Rajdhani Bold | white → amber above 72 % of top speed |
| Unit | `SpeedUnit` | Under speed | 14 px Barlow SemiBold | `KM/H` |
| Gear | `GearLabel` | Speed card, right | 36 px Rajdhani | muted `N`, amber in gear |
| Tach | `TachBar` | Speed card, right | 118 × 6 rail | cyan → amber → red near limiter |
| Lap | `LapLabel` | Race card | 15 px silver | `LAP n/m`, `FREE DRIVE` |
| Race time | `TimeLabel` | Race card | 30 px Rajdhani SemiBold | `MM:SS.mmm` |
| Pause | `PauseButton` | Top-right | 58 px circular | normal / hover / pressed |
| Nitro | `NitroBar` | Bottom-centre rail | 392 × 16 | cyan charge, lime ready, white boost |
| Nitro state | `NitroReadyLabel` | Above rail | 15 px lime | `READY` when full |
| Drift | `DriftPanel` | Right edge | 52 px amber score | fades in only while drifting |
| Drift combo | `DriftComboLabel` | Under score | 28 px lime | `xN` above ×1 |
| Drift popup | `DriftPopup` | Centre-low | 34 px | `+points` lime, `DRIFT LOST` red |
| Countdown | `CountdownLabel` | Centre | 96 px | `3/2/1` white, `GO!` lime |
| Results | `ResultsPanel` | Centre card | amber rule, violet-free | totals, best lap, drift |
| Performance | `PerformanceLabel` | Under speed card | 16 px lime mono-ish | toggled by tapping speed |

## Touch controls

The multitouch model is unchanged: per-device-index ownership, analog steering
with a 0.12 deadzone, simultaneous throttle + steer + nitro + handbrake, safe-area
conversion and release-on-focus-loss all remain in `mobile_controls.gd`.

Only the drawing changed:

- steering pad: charcoal disc, cyan knob, chevrons at the extremes;
- accelerate: amber rim, filled chevron;
- brake: red rim, three bars;
- nitro: cyan rim, double chevron;
- handbrake: lime rim, drift arc.

Every target keeps the previous minimum size (≥ 66 px, up to 132 px on tablets)
and the tested layout maths is untouched.

## Menus

- **Main menu**: live 3D hero car over a lighter navy shade; 76 px Rajdhani
  wordmark; cyan kicker; subtitle in Barlow; the single primary action is the
  amber `START RACE` button, secondary actions stay charcoal glass.
- **Garage**: the existing showroom stage and statistics; panel restyled as a
  cyan-ruled glass card; name in Rajdhani; primary action `RACE THIS CAR`.
- **Pause**: one card, amber rule, `RACE PAUSED` kicker, primary `RESUME`,
  secondary restart / FPS / menu. Progress copy is explicit ("your lap timer is
  stopped").

## Responsive and accessibility behaviour

- Layout is anchor-based; the HUD was checked at 16:9, 19.5:9, 20:9, 4:3 and
  800×360 through the automated suite.
- The nitro rail is asserted not to intersect any touch target or the steering
  pad at every tested aspect ratio (`tests/test_interface.gd`).
- Contrast is measured, not assumed: white on the card is ≥ 7:1 and cyan on the
  card ≥ 4.5:1 in the suite.
- Buttons keep ≥ 44 px targets; the pause button is 58 px.
- Focus states exist for gamepad/keyboard navigation and are cyan, not invisible.

## What was intentionally not done

- No icon font or external UI sprite sheet; glyphs are vector-drawn or text.
- No blur shader: mobile GPUs pay for full-screen blur, and a translucent card
  already separates text from the road.
- No per-frame layout rebuilds; the layout recomputes on resize and safe-area
  change only.
