# Gate 2 — Android device acceptance checklist

**Status: not yet executed.** Gate 2 cannot be signed off from the build
machine. It has no display, touch panel, GPU or Android hardware, so nothing in
this document has been run. Every result field below is blank on purpose: fill
it on a real device, then attach the record to the Gate 2 PR.

Gate 3 (rivals/traffic) must not start until this pass is complete and signed.

---

## 1. Build under test

| Field | Value |
| --- | --- |
| Workflow | `Android APK` (`.github/workflows/android-apk.yml`) |
| Run | [46376872123](https://github.com/brokadevelopers-254/Racing-/actions/runs/46376872123) — green, includes the Gate 2 session probe |
| Commit | `b2f95bceb515d0471f75d9c45b51cafe26fb5a1b` (acceptance head: fixes + docs) |
| Artifact name | `NairobiRacing-debug-apk-7ca7e71c1aa009c431d572eec6ca2a429e9f8929` |
| Artifact size | **28,288,189 bytes** |
| Artifact SHA-256 | `1686ddaa301dc23394d0db3710f6f6bb8f7cc07fda8e8b2abfac23e2da7238a9` |
| Artifact ID | `15355989168` (expires 2026-12-14) |
| Package | `com.nairobiracing.game` |
| Version | `0.1.0` (versionCode 1) |
| ABI | `arm64-v8a` only |
| Renderer | Godot 4.7.2 Mobile |

The artifact name embeds the pull request's test-merge SHA, not the branch
commit, so it is guaranteed to change with every push. If the head moves again,
use the artifact of the newest green `Android APK` run on the acceptance branch
and record its name, size and digest here before testing. This build (the
acceptance head) is the one that contains the seven pause/restart/drift/visual
fixes, so do not test the earlier `d82cea2d…` Gate 2 APK unless you are
reproducing the pre-fix behaviour.

## 2. Install

```bash
# 1. Download the artifact zip from the run page (Artifacts → NairobiRacing-debug-apk-*)
unzip NairobiRacing-debug-apk-*.zip        # contains build/NairobiRacing-debug.apk

# 2. Verify the download
sha256sum NairobiRacing-debug.apk          # must match the digest above

# 3. Install over USB (device in developer mode, USB debugging on)
adb devices                                # device must show "device", not "unauthorized"
adb install -r NairobiRacing-debug.apk     # expect "Success"
```

Alternative without ADB: copy the APK to the phone and open it; allow "Install
unknown apps" for the file manager when prompted.

Debug builds are not signed for release and are not Play-Store distributable.
Uninstall with `adb uninstall com.nairobiracing.game`.

**Launch check:** icon "Nairobi Racing" appears; the game opens to the main menu
within 5 s of a cold start and does not show a black frame for more than a
second.

- Cold start time: ______ s
- Launch result: ______

## 3. Before starting

- Charge above 50 %, disable battery saver, disable "adaptive battery" for the
  app, enable Do Not Disturb, lock auto-rotate to landscape.
- Close other apps; reboot the phone before the thermal run.
- Enable the in-game overlay: on the race HUD, tap the **speed readout**
  (top-left). It shows `FPS 60 16.7 ms MEM 000 MB DC 000`. Leave it on for all
  performance runs; its state persists across launches as a save-format check.
- Optional but preferred: `adb shell screenrecord /sdcard/gate2.mp4` for the
  handling and multitouch runs, and `adb shell dumpsys gfxinfo
  com.nairobiracing.game framestats` afterwards.

Record device facts:

| Field | Value |
| --- | --- |
| Device / model | |
| SoC / RAM | |
| Android version | |
| Screen size / refresh rate | |
| Test date / tester | |

## 4. Handling — all three cars

Run each car in **Free Drive**, then one race lap per car.

1. Garage → select Safari Rally GT → Race.
2. Accelerate to ~100 km/h on a straight: note whether the car tracks straight
   without steering input and whether the HUD speed matches the sensation.
3. Brake hard from 100 km/h: note stopping distance in car lengths, ABS-like
   stability, and whether the nose dives smoothly.
4. Turn at 60 km/h with steady throttle: the car should grip with mild
   understeer, not snap.
5. Repeat 2–4 in Nganya 111 Turbo and Savannah V8 Cruiser.

| Check | Pass criteria | Result |
| --- | --- | --- |
| Straight-line stability | no drift/pull at 100 km/h with hands off | |
| Acceleration feel | rally quickest, nganya heaviest, all reach 100 km/h under 4 s | |
| Braking | straight stop from 100 km/h, no spin, no wall-clipping | |
| Cornering | grip until ~60 km/h, progressive understeer above | |
| Per-car difference | three cars feel distinct without feeling broken | |
| Recovery key (R / gamepad Y) | returns to the nearest street, upright, 0 km/h | |

## 5. Drifting

1. Get to ~70 km/h, hold **DRIFT** (handbrake) and steer into a roundabout.
2. Hold the slide for 2–3 s, then release the handbrake and countersteer.
3. Repeat with throttle held through the slide.

| Check | Pass criteria | Result |
| --- | --- | --- |
| Slide initiation | rear steps out within ~0.5 s of handbrake + steer | |
| Controllability | can hold an angle without spinning | |
| Recovery | straightens within ~1 s of release, no tank-slapper | |
| Scoring | score climbs during the slide, combo shows ×2…×5 on long drifts | |
| Bank popup | releasing shows `DRIFT +points` with the earned multiplier (not ×1) | |
| Cancel | hitting a wall mid-slide shows `DRIFT LOST` and adds nothing | |
| Smoke / skid marks | rear-wheel smoke and two dark strips appear, marks persist and fade | |
| Rear wheel lock | rear wheels stop spinning while the handbrake is held | |

## 6. Nitro

| Check | Pass criteria | Result |
| --- | --- | --- |
| Engage | NOS button gives an immediate shove; flames and FOV kick appear | |
| Meter | bar drains over ~3.5 s, then refills over ~6 s, READY label returns | |
| Stability | boost in a straight line and mid-corner does not add slip | |
| Repeat press | holding NOS does not chain a second burst | |
| HUD | speed, gear and rpm react; no flicker or layout shift | |

## 7. Camera

| Check | Pass criteria | Result |
| --- | --- | --- |
| Chase framing | car sits lower-third, road visible ahead at all speeds | |
| Drift look | camera yaws toward travel direction without losing the car | |
| Boom / FOV | pulls back and widens with speed, tightens when slowing | |
| Wall clip | reverse into a wall/building: camera pulls in, never shows inside geometry | |
| Ground | camera never dips under the road on crests or kerbs | |
| Impact shake | wall hit produces a short shake that settles | |
| Modes | C / gamepad cycle: CHASE → BUMPER → HOOD → AERIAL, each usable | |

## 8. Simultaneous multi-touch

Use both thumbs; the left thumb owns steering anywhere in the left 46 % of the
screen, the right thumb owns the pedals.

| Combination | Pass criteria | Result |
| --- | --- | --- |
| steer + accelerate | both act at once, no dropped finger | |
| steer + accelerate + nitro | three fingers, all held | |
| steer + handbrake + brake | drift entry while slowing | |
| accelerate + brake together | both register, car does not stutter/lock | |
| slide thumb off a pedal | action releases cleanly, no stuck throttle | |
| screen edge / notch | no button under a notch or gesture bar on this device | |
| pause tap | tapping RESUME does not leave throttle or steering held | |
| app switch | backgrounding and returning releases all inputs | |

Also confirm the steering pad centre stays put while steering (it must not
recentre under the thumb) and that the wheel knob follows the thumb.

## 9. 30 vs 60 FPS

Race + Free Drive, overlay visible, 90 s each target.

1. Pause → TARGET FPS (30) → resume; drive a full lap.
2. Repeat at 60.
3. Kill and relaunch: the chosen target must persist.

| Target | Min FPS | Avg FPS | Frame time p95 | Result |
| --- | --- | --- | --- | --- |
| 60 | | | | |
| 30 | | | | |

Pass criteria: the 60 FPS target averages ≥ 55 FPS on this device, the 30 FPS
target is pinned at ~30 with no oscillation, and neither stutters when the nitro
or drift effects start. If the device cannot hold 60, record the model; the
30 FPS target is the fallback and must be smooth.

## 10. Memory

With the overlay on, record `MEM`:

1. At the main menu, after cold start.
2. After 5 minutes of racing (enter/exit the race twice).
3. After 10 minutes of drifting with marks and smoke.

Also capture the process total:

```bash
adb shell dumpsys meminfo com.nairobiracing.game | head -20
```

| Sample | In-game MEM | PSS total |
| --- | --- | --- |
| Cold start / menu | | |
| 5 min racing | | |
| 10 min drifting | | |

Pass criteria: PSS stays under ~600 MB on a 4 GB device and does not grow
monotonically across scene changes (no leak per race restart).

## 11. Thermal and battery

1. Charge to 80 %, unplug, note the battery temperature
   (`adb shell dumpsys battery | grep temperature`, value is tenths of °C).
2. Race at the 60 FPS target for 15 minutes, overlay visible.
3. Record FPS and battery temperature every 3 minutes.

| Minute | FPS | Battery °C | Notes |
| --- | --- | --- | --- |
| 0 | | | |
| 3 | | | |
| 6 | | | |
| 9 | | | |
| 12 | | | |
| 15 | | | |

Pass criteria: no frame rate cliff (a drop of more than 20 % sustained), no
thermal-throttle stutter that makes drifting impossible, and battery
temperature stays below the device's throttling threshold.

## 12. Save, settings, pause and scene transitions

| Check | Pass criteria | Result |
| --- | --- | --- |
| FPS target persists | choose 30, force-stop the app, relaunch → still 30 | |
| Overlay persists | overlay state survives a relaunch | |
| Vehicle persists | select a car in the garage, quit, relaunch → still selected | |
| Best lap persists | set a lap, return to the menu, best lap is shown | |
| Pause | pause button freezes the car, clock and countdown; menu appears | |
| Resume | returns to the race with the clock continuing where it stopped | |
| Restart | pause → RESTART loads a fresh countdown with the car reset | |
| Menu from pause | pause → MAIN MENU returns to the menu, unpaused | |
| Race → results → menu | finishing shows results, MAIN MENU works | |
| Repeated transitions | race → menu → race → pause → restart ×5 shows no growth or stuck input | |
| Corrupt save | (optional, adb) `adb shell run-as com.nairobiracing.game rm files/nairobi_racing_save.json` → app starts on defaults | |

## 13. Audio / haptics

The engine tone is still the Gate 1 synthesised placeholder; assess only that it
rises with rpm, that there is no clipping/popping, and that it stops on pause.
Haptics are not implemented in Gate 2.

## 14. Known issues to expect (not regressions)

- Flat roof caps sit on a curved glass cabin; at some angles a 1 cm gap is
  visible along the roof edge of the rally car and the matatu.
- Particles are unlit billboards (soft disc texture, no lighting), and skid
  marks are a flat quad strip without decal projection onto kerbs.
- Wheel arches are simple dark boxes, so flares look blocky up close.
- Headlights are two spot lights per car; they are subtle in daylight.
- Body panels are single-sided-lofted but rendered with culling disabled, so
  interiors of the shell can be seen through the glass.
- Engine audio is a placeholder synthesised tone.

## 15. Sign-off

Gate 2 passes device acceptance only when every section above is filled and the
two performance gates (60 FPS average ≥ 55, no thermal cliff) are met, or a
documented device-specific exception is accepted in the PR.

| Item | Value |
| --- | --- |
| Tester | |
| Date | |
| Device | |
| Build (artifact digest) | |
| Verdict | pass / pass with exceptions / fail |
| Blocking issues filed | |
| Notes | |
