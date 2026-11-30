# Nairobi Racing

A native **Unreal Engine 5 C++ racing game** set in Nairobi, Kenya — built by migrating the
original React/Three.js prototype into a real standalone game architecture.

The Nairobi identity is the point: Uhuru Highway, Kenyatta Avenue, Moi Avenue, KICC,
Times Tower, Nyayo Stadium, left-hand matatu traffic, and a CBD street circuit that keeps
the prototype's landmarks and checkpoints in their relative positions.

> **Status: migrating to Godot 4.7.2 as the shipping target.** The native Godot
> project in [`GodotProject/`](GodotProject) passes headless validation (443 rule,
> handling, drift, camera and layout checks, a 43-check in-scene physics probe and a
> 49-check save/pause/scene-routing session probe),
> imports cleanly and exports a signed Android **debug APK** from the tracked
> `Android Debug` preset; `.github/workflows/android-apk.yml` automates that build.
> Gate 2 added a tuned arcade handling model, drifting with scoring and skid marks,
> nitro feedback, a clip-aware chase camera, an analog multi-touch HUD and stylized
> cars — see [GATE2_VEHICLE](Documentation/Migration/GATE2_VEHICLE.md). Gate 2 is
> awaiting the physical-device acceptance pass in
> [GATE2_DEVICE_ACCEPTANCE](Documentation/Migration/GATE2_DEVICE_ACCEPTANCE.md)
> before Gate 3 starts.
> See [GODOT_MIGRATION](Documentation/Migration/GODOT_MIGRATION.md) for the Gate 0/1
> foundation and everything still unverified (no device run, no FPS/thermal claims).
> No Unreal compilation has ever been performed in this environment; the Unreal C++
> foundation remains an uncompiled historical reference. Read
> [TOOLCHAIN_STATUS](Documentation/Environment/TOOLCHAIN_STATUS.md) before claiming
> anything about it runs.

## Repository layout

```text
NairobiRacing.uproject        Unreal 5.8 project (Chaos Vehicles, Enhanced Input, Niagara, MetaSounds)
Source/
  NairobiRacing/              Single runtime game module
    Core/                     Shared types + engine-free, unit-tested race rules
    GameModes/                Race game mode, replicated game state, player state/controller
    Vehicles/                 Chaos vehicle pawn + data-driven vehicle configuration
    VehiclePhysics/           Chaos setup, nitrous, recovery
    Race/                     Server-authoritative checkpoint/lap/standings manager
    AI/                       Racing-line rival controllers
    Traffic/                  Nairobi traffic director + traffic vehicles
    World/                    Track data asset, checkpoint gates, procedural greybox builder
    Weather/                  Server-authoritative weather + handling grip
    Camera/                   Chase/bumper/hood/aerial/cockpit rig
    Audio/                    Layered, parameter-driven vehicle audio
    UI/                       Canvas HUD (UMG widgets land in Gate 4)
    Online/                   Online service boundary (no provider configured yet)
    Progression/              XP and driver level
    SaveSystem/               Native save profile, local records, ghost laps
    Tests/                    Unreal automation tests
Config/                       Engine/game/input ini
Content/                      Data/ (migrated CSV), Maps, Vehicles, Environment, Audio, ...
LegacyWebPrototype/           The original React/Three.js app, preserved as migration reference
GodotProject/                 Native Godot 4.7.2 Android game (active shipping target)
  data/                       Generated metres JSON + hashed data manifest
Documentation/                Architecture, migration, assets, testing, release
Tools/                        Migration exporter, data validator, sim harness, editor scripts
```

## Quick start — Godot 4.7.2 (active target)

```bash
npx tsx Tools/Migration/export_godot_track_data.ts   # regenerate Godot data
godot --headless --path GodotProject --editor --quit  # import/validate
godot --headless --path GodotProject --script res://tests/run_tests.gd
godot --headless --path GodotProject res://tests/vehicle_probe.tscn  # physics probe
godot --path GodotProject                            # play (menu -> race)
```

Android debug APK (needs JDK 17 and the Android SDK; the workflow pins both):

```bash
godot --headless --path GodotProject --export-debug "Android Debug" dist/NairobiRacing-debug.apk
```

Data pipeline, CI details, verification evidence and honest limitations live in
[GODOT_MIGRATION](Documentation/Migration/GODOT_MIGRATION.md). The engine-free
Unreal/legacy checks below still run and are still useful.

## Quick start (no Unreal required)

```bash
./Tools/verify_project.sh
```

Runs the compiled rule tests, the legacy prototype suite, regenerates and diffs the
migrated map data, then validates the DataTable contracts.

```bash
npx tsx Tools/Migration/export_track_data.ts   # regenerate Content/Data/** from the legacy map
./Tools/SimHarness/run_tests.sh                # compile + run the engine-free rules
cd LegacyWebPrototype && npx tsx --test src/game/nairobiLogic.test.ts
```

## Quick start (Windows + Unreal Engine 5.8)

1. Install UE 5.8 and Visual Studio 2022 (Game development with C++).
2. `git lfs install && git lfs pull`, then generate project files and build
   `NairobiRacingEditor` (Development | Win64).
3. Run `py "<ProjectDir>/Tools/Unreal/create_startup_map.py"` in the editor to create the
   binary startup map (maps cannot be authored outside the editor).
4. Create `DA_NairobiCircuit` and import `Content/Data/Track/*.csv` as DataTables
   (property names already match), then assign it to the game mode.
5. Press Play — the greybox circuit, checkpoint gates and traffic build from data.

Full detail, including every manual step and its reason, is in
[TOOLCHAIN_STATUS](Documentation/Environment/TOOLCHAIN_STATUS.md).

## Driving controls (defaults)

| Action | Keyboard | Gamepad |
| --- | --- | --- |
| Throttle / brake-reverse | W / S (also ↑/↓) | Right trigger |
| Steer | A / D (also ←/→) | Left stick X |
| Handbrake / drift | Space | Face button left |
| Nitrous | Left Shift | Left shoulder |
| Change camera | C | Right shoulder |
| Recover to road | R | Face button top |
| Look back | B | Right stick click |
| Pause (standalone) | P | Start |

Enhanced Input assets are the shipping path; the legacy axis mappings in
`Config/DefaultInput.ini` keep the project drivable before those assets exist.

## Documentation

| Document | Contents |
| --- | --- |
| [Gate 0 audit](Documentation/Migration/GATE0_AUDIT.md) | Authoritative source decision, data/feature contracts, baseline evidence |
| [Godot migration](Documentation/Migration/GODOT_MIGRATION.md) | Engine pin, layout, data pipeline, CI, verification record, limitations |
| [Implementation blueprint](Documentation/Architecture/BLUEPRINT.md) | The 15-point technical plan, milestones, infrastructure, risks |
| [Architecture](Documentation/Architecture/ARCHITECTURE.md) | Module/class map, data flow, authority boundaries, conventions |
| [Migration map](Documentation/Migration/MIGRATION_MAP.md) | Full prototype audit and feature-by-feature disposition |
| [Networking](Documentation/Architecture/NETWORKING.md) | Server authority, validation, prediction, backend decision |
| [Performance](Documentation/Architecture/PERFORMANCE.md) | Budgets, scalability profiles, profiling plan |
| [Risks](Documentation/Architecture/RISKS.md) | Known technical risks and unresolved decisions |
| [Asset standards](Documentation/AssetPipeline/ASSET_STANDARDS.md) | Naming, LODs, textures, licensing, temporary-asset policy |
| [Asset manifest](Documentation/AssetPipeline/ASSET_MANIFEST.csv) | Every required asset, source, licence, status |
| [Test plan](Documentation/Testing/TEST_PLAN.md) | Automated/manual matrices, what passes today, what is blocked |
| [Release checklist](Documentation/RELEASE_CHECKLIST.md) | Gate definitions and shipping checklist |
| [Toolchain status](Documentation/Environment/TOOLCHAIN_STATUS.md) | What was actually compiled/executed, what was not |

## What is deliberately not claimed

- The Godot game has **not** run on a physical Android device; no frame-rate,
  thermal or device-compatibility claims exist.
- Godot car handling, suspension and drift are untuned starting points.
- The Godot APK workflow produces a **debug QA** artifact, not a signed release;
  it is green in CI and also exports locally.
- All Godot city/vehicle geometry is procedural greybox, not production art.
- No Unreal build has succeeded yet in this environment (no engine available).
- No editor session, Play-In-Editor run, packaged build, or screenshot exists.
- No multiplayer session has been run; the online layer is an explicit, documented boundary.
- All 3D art in the repository is engine-primitive greybox placeholder, clearly labelled as such.
- The migrated vehicle presets are tuning *starting points*, not validated Chaos handling.

## Legacy prototype

The original web prototype lives untouched (apart from the move) in
`LegacyWebPrototype/` and still runs with `npm install && npm run dev`. It is the migration
reference for map geometry, weather profiles, traffic archetypes and feature behaviour.
