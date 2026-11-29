import test from 'node:test';
import assert from 'node:assert/strict';
import {
  ALL_OBSTACLE_COLLIDERS,
  FINISH_LINE,
  NAIROBI_LANDMARKS,
  NAIROBI_ROUNDABOUTS,
  NAIROBI_STREETS,
  PLAYER_SPAWN,
  computeWayfindingGuidance,
  findNearestStreetPose,
  getActiveCircuitLegRange,
  getStreetNameAt,
  hasCrossedFinishLine,
  isApproachingFinishLine,
  isAtFinishLine,
} from './nairobiMap';
import {
  NITRO_ACTIVE_DURATION,
  NITRO_COOLDOWN_DURATION,
  createInitialPlayerState,
  stepFinishLineStop,
  stepVehiclePhysics,
} from './physics';
import {
  computePlayerRacePosition,
  computeRivalDirectionTrackers,
  createRivalRacers,
  getCircuitNextTurnHint,
  stepRivalRacers,
} from './rivals';
import {
  clearLeaderboard,
  loadLeaderboard,
  parseLeaderboardEntries,
  saveLapResult,
} from './leaderboard';
import {
  loadControlSettings,
  sanitizeControlSettings,
  saveControlSettings,
} from './controlSettings';
import {
  computeObstacleAvoidanceSteer,
  createSignalPhase,
  createTrafficFleet,
  detectForwardObstacle,
  getLeftHandLaneCoord,
  stepSignalPhase,
  stepTrafficFleet,
} from './traffic';
import {
  clearBestLapGhost,
  loadBestLapGhost,
  sampleGhostPoseAtTime,
  saveBestLapGhost,
} from './ghost';
import { cycleWeatherCondition, getWeatherProfile } from './weather';
import {
  createPedestrianCrowd,
  isPointInsideBuilding,
  stepPedestrianCrowd,
} from './pedestrians';
import {
  GAUGE_MAX_KMH,
  GAUGE_MIN_DEG,
  GAUGE_OPTIMAL_SHIFT_RPM,
  GAUGE_SWEEP_DEG,
  computeGearIndicatorMetrics,
  computeSpeedGaugeMetrics,
  describeGaugeArc,
  resolveTargetRpm,
  smoothGaugeValue,
} from './speedometer';

test('player spawns on Kenyatta Avenue with clear forward path', () => {
  const player = createInitialPlayerState('rally');
  assert.equal(getStreetNameAt(player.x, player.z), 'Kenyatta Avenue');
  // Simulate 1.5 seconds of coasting with zero input: must not collide
  const idle = {
    throttle: false,
    brake: false,
    left: false,
    right: false,
    drift: false,
    boost: false,
  };
  for (let i = 0; i < 45; i++) {
    const res = stepVehiclePhysics(player, idle, 1 / 30);
    assert.equal(res.collided, false);
  }
  // Also simulate 1.5 seconds straight throttle from spawn: clear road ahead to Uhuru Hwy roundabout
  const accelPlayer = createInitialPlayerState('rally');
  const go = { ...idle, throttle: true };
  for (let i = 0; i < 45; i++) {
    const res = stepVehiclePhysics(accelPlayer, go, 1 / 30);
    assert.equal(res.collided, false);
  }
  assert.ok(accelPlayer.x > PLAYER_SPAWN.x + 15, 'car should advance east down Kenyatta Ave');
});

test('wayfinding guidance points accurately toward KICC and detects arrival', () => {
  const kicc = NAIROBI_LANDMARKS.find((l) => l.id === 'kicc')!;
  const start = createInitialPlayerState('rally');
  const guidance = computeWayfindingGuidance(start.x, start.z, start.heading, kicc);
  assert.equal(guidance.currentStreet, 'Kenyatta Avenue');
  assert.equal(guidance.arrived, false);
  assert.ok(guidance.distanceMeters > 100);

  const arrived = computeWayfindingGuidance(kicc.waypointX + 4, kicc.waypointZ - 3, 0, kicc);
  assert.equal(arrived.arrived, true);
  assert.match(arrived.instruction, /Arrived/);
});

test('left-hand Kenyan lane placement puts northbound on -X and eastbound on -Z', () => {
  const nbX = getLeftHandLaneCoord('ns', -152, -1, 28, 0);
  const sbX = getLeftHandLaneCoord('ns', -152, 1, 28, 0);
  assert.ok(nbX < -152, 'northbound (-Z) keeps left (-X)');
  assert.ok(sbX > -152, 'southbound (+Z) keeps left (+X)');

  const ebZ = getLeftHandLaneCoord('ew', -72, 1, 26, 0);
  const wbZ = getLeftHandLaneCoord('ew', -72, -1, 26, 0);
  assert.ok(ebZ < -72, 'eastbound (+X) keeps left (-Z)');
  assert.ok(wbZ > -72, 'westbound (-X) keeps left (+Z)');
});

test('traffic fleet contains all Nairobi archetypes and advances smoothly', () => {
  const fleet = createTrafficFleet();
  const types = new Set(fleet.map((a) => a.archetype));
  assert.ok(types.has('matatu'));
  assert.ok(types.has('bodaboda'));
  assert.ok(types.has('cityhoppa'));
  assert.ok(types.has('saloon'));
  assert.ok(types.has('safari'));

  const signal = createSignalPhase();
  stepSignalPhase(signal, 7);
  assert.equal(signal.state, 'ns-amber');
  stepSignalPhase(signal, 2);
  assert.equal(signal.state, 'ew-green');

  const player = createInitialPlayerState('rally');
  const snapshotBefore = fleet[0].progress;
  for (let i = 0; i < 30; i++) {
    stepTrafficFleet(fleet, signal, player, 0.033);
  }
  assert.notEqual(fleet[0].progress, snapshotBefore);
});

test('vehicle physics handles steering, drift, boost, RPM, and solid building collisions', () => {
  const player = createInitialPlayerState('rally');
  const boostInput = {
    throttle: true,
    brake: false,
    left: false,
    right: false,
    drift: false,
    boost: true,
  };
  for (let i = 0; i < 30; i++) {
    stepVehiclePhysics(player, boostInput, 0.03);
  }
  assert.ok(player.kmh > 90, 'car accelerates rapidly under boost (> 90 km/h)');
  assert.ok(player.rpm > 2400, 'RPM climbs under load');
  assert.ok(player.nitro < 100, 'boost consumes nitro');

  // Initiate handbrake drift
  const driftInput = {
    throttle: true,
    brake: false,
    left: false,
    right: true,
    drift: true,
    boost: false,
  };
  for (let i = 0; i < 15; i++) {
    stepVehiclePhysics(player, driftInput, 0.03);
  }
  assert.equal(player.isDrifting, true);
  assert.ok(player.driftScoreActive > 0, 'drifting earns live drift points');

  // Place player next to KICC collider moving into it
  const kiccBlock = ALL_OBSTACLE_COLLIDERS.find((b) => b.id === 'blk-kicc')!;
  player.x = kiccBlock.x - kiccBlock.halfW - 1.5;
  player.z = kiccBlock.z;
  player.vx = 25;
  player.vz = 0;
  const colRes = stepVehiclePhysics(
    player,
    { throttle: false, brake: false, left: false, right: false, drift: false, boost: false },
    0.016,
  );
  assert.equal(colRes.collided, true);
  assert.ok(colRes.impactSpeed > 15);
  assert.ok(player.x <= kiccBlock.x - kiccBlock.halfW - 1.9, 'player pushed outside building');
});

test('AI rival racers advance around Nairobi circuit and update race standings', () => {
  const rivals = createRivalRacers();
  assert.equal(rivals.length, 4);
  const player = createInitialPlayerState('rally');
  const startX = rivals[0].x;

  for (let i = 0; i < 90; i++) {
    stepRivalRacers(rivals, player, i * 0.033, 0.033);
  }
  assert.ok(rivals[0].x > startX + 20, 'rivals accelerate east down Kenyatta Avenue');

  const standingIdle = computePlayerRacePosition(player.x, player.z, 0, rivals);
  assert.equal(standingIdle.totalRacers, 5);
  assert.ok(standingIdle.position > 1, 'idle player drops behind advancing rivals');

  const kicc = NAIROBI_LANDMARKS.find((l) => l.id === 'kicc')!;
  const standingAhead = computePlayerRacePosition(kicc.waypointX, kicc.waypointZ, 5, rivals);
  assert.equal(standingAhead.position, 1, 'player ahead on checkpoints takes 1st place');
});

test('nearest-street recovery puts off-road vehicle safely back on a street facing target', () => {
  const kicc = NAIROBI_LANDMARKS.find((l) => l.id === 'kicc')!;
  const pose = findNearestStreetPose(-180, 12, kicc.waypointX, kicc.waypointZ);
  assert.ok(Math.abs(pose.x - -152) < 12, 'snaps onto Uhuru Highway near Uhuru Park');
});

test('localStorage leaderboard saves, sorts, and trims to top 5 fastest lap times', () => {
  const backing = new Map<string, string>();
  const mockStorage: Storage = {
    get length() {
      return backing.size;
    },
    clear: () => backing.clear(),
    getItem: (k: string) => backing.get(k) ?? null,
    key: (i: number) => Array.from(backing.keys())[i] ?? null,
    removeItem: (k: string) => {
      backing.delete(k);
    },
    setItem: (k: string, v: string) => {
      backing.set(k, v);
    },
  };

  const times = [64.5, 51.2, 58.9, 46.15, 72.0, 49.8];
  let latestEntries = loadLeaderboard(mockStorage);
  assert.equal(latestEntries.length, 0);

  for (const t of times) {
    const res = saveLapResult(
      {
        lapTimeSeconds: t,
        presetId: 'rally',
        vehicleName: 'Safari Rally GT',
        topSpeedKmh: 210,
        driftScore: 300,
        racePosition: 1,
      },
      mockStorage,
    );
    latestEntries = res.entries;
  }

  assert.equal(latestEntries.length, 5, 'keeps only the top 5 fastest lap times');
  assert.deepEqual(
    latestEntries.map((e) => e.lapTimeSeconds),
    [46.15, 49.8, 51.2, 58.9, 64.5],
    'sorts fastest lap times ascending and drops 72.0s',
  );

  // A slower 6th/7th time should not enter top 5
  const slowRes = saveLapResult(
    {
      lapTimeSeconds: 95.4,
      presetId: 'nganya',
      vehicleName: 'Nganya 111 Turbo',
      topSpeedKmh: 165,
      driftScore: 100,
      racePosition: 4,
    },
    mockStorage,
  );
  assert.equal(slowRes.rank, null);
  assert.equal(loadLeaderboard(mockStorage).length, 5);

  // Corrupted JSON recovers cleanly
  assert.deepEqual(parseLeaderboardEntries('{bad json'), []);
  clearLeaderboard(mockStorage);
  assert.deepEqual(loadLeaderboard(mockStorage), []);
});

test('auto-drive moves car forward automatically and honors brake and sensitivity settings', () => {
  const idle = {
    throttle: false,
    brake: false,
    left: false,
    right: false,
    drift: false,
    boost: false,
  };

  // Auto-drive ON moves vehicle east down Kenyatta Avenue without holding accelerate
  const cruiseCar = createInitialPlayerState('rally');
  for (let i = 0; i < 45; i++) {
    stepVehiclePhysics(cruiseCar, idle, 1 / 30, ALL_OBSTACLE_COLLIDERS, {
      autoDrive: true,
      cruiseSpeedRatio: 0.56,
    });
  }
  assert.ok(cruiseCar.kmh > 40, 'auto-drive moves car forward without throttle held');
  assert.ok(cruiseCar.x > PLAYER_SPAWN.x + 12, 'auto-drive advances down Kenyatta Ave');

  // Holding brake decelerates an auto-driving car sharply
  const beforeBrakeKmh = cruiseCar.kmh;
  for (let i = 0; i < 20; i++) {
    stepVehiclePhysics(cruiseCar, { ...idle, brake: true }, 1 / 30, ALL_OBSTACLE_COLLIDERS, {
      autoDrive: true,
      brakeSensitivity: 1.4,
    });
  }
  assert.ok(cruiseCar.kmh < beforeBrakeKmh, 'brake slows down auto-driving vehicle');

  // Higher steering sensitivity produces a larger heading change
  const lowSteer = createInitialPlayerState('rally');
  const highSteer = createInitialPlayerState('rally');
  lowSteer.vx = 25;
  highSteer.vx = 25;
  for (let i = 0; i < 15; i++) {
    stepVehiclePhysics(lowSteer, { ...idle, right: true }, 0.03, ALL_OBSTACLE_COLLIDERS, {
      steeringSensitivity: 0.6,
    });
    stepVehiclePhysics(highSteer, { ...idle, right: true }, 0.03, ALL_OBSTACLE_COLLIDERS, {
      steeringSensitivity: 1.6,
    });
  }
  assert.ok(highSteer.heading > lowSteer.heading + 0.15, 'steeringSensitivity scales turn rate');

  // Control settings sanitize & persist
  const clean = sanitizeControlSettings({ steeringSensitivity: 99, accelSensitivity: 0.1 });
  assert.equal(clean.steeringSensitivity, 1.8);
  assert.equal(clean.accelSensitivity, 0.6);
  const bag = new Map<string, string>();
  const store = {
    getItem: (k: string) => bag.get(k) ?? null,
    setItem: (k: string, v: string) => {
      bag.set(k, v);
    },
  };
  saveControlSettings(clean, store);
  assert.equal(loadControlSettings(store).steeringSensitivity, 1.8);
});

test('engine temperature heats up during sustained acceleration and cools when coasting/braking', () => {
  const car = createInitialPlayerState('rally');
  const startTemp = car.engineTemp;
  const accel = {
    throttle: true,
    brake: false,
    left: false,
    right: false,
    drift: false,
    boost: false,
  };
  for (let i = 0; i < 90; i++) {
    stepVehiclePhysics(car, accel, 1 / 30);
  }
  const hotTemp = car.engineTemp;
  assert.ok(hotTemp > startTemp + 20, 'sustained acceleration heats engine temperature');

  // Coast & brake cools engine temperature back down
  const brakeInput = { ...accel, throttle: false, brake: true };
  for (let i = 0; i < 90; i++) {
    stepVehiclePhysics(car, brakeInput, 1 / 30);
  }
  assert.ok(car.engineTemp < hotTemp - 15, 'coasting and braking cools engine temperature');
});

test('direction identifiers locate rival racers on side streets and compute next circuit turn', () => {
  const player = createInitialPlayerState('rally');
  const rivals = createRivalRacers();
  // Place rival-1 south down Moi Avenue (x = 88)
  rivals[0].x = 88;
  rivals[0].z = 38;
  rivals[0].checkpointsCleared = 1;

  // From spawn far west on Kenyatta Ave, bearing is slightly right within forward cone -> AHEAD
  const fromSpawn = computeRivalDirectionTrackers(
    player.x,
    player.z,
    player.heading,
    0,
    rivals,
  );
  const wanjikuFar = fromSpawn.find((t) => t.id === 'rival-1')!;
  assert.equal(wanjikuFar.isLeader, true);
  assert.equal(wanjikuFar.streetName, 'Moi Avenue');
  assert.equal(wanjikuFar.directionLabel, 'AHEAD');
  assert.ok(wanjikuFar.distanceMeters > 300);

  // Near Moi Ave intersection facing East, rival down Moi Ave is squarely to the RIGHT
  const nearCorner = computeRivalDirectionTrackers(76, -77, Math.PI / 2, 0, rivals);
  assert.equal(nearCorner.find((t) => t.id === 'rival-1')!.directionLabel, 'RIGHT');

  // Near Moi Ave / Kenyatta Ave corner heading East -> next turn hint points RIGHT down Moi Ave
  const turnHint = getCircuitNextTurnHint(76, -77, Math.PI / 2, 0);
  assert.equal(turnHint.direction, 'RIGHT');
  assert.equal(turnHint.isOffRoute, false);

  // Far off active Kenyatta->KICC leg flags off-route alert
  const offRouteHint = getCircuitNextTurnHint(216, 350, Math.PI / 2, 0);
  assert.equal(offRouteHint.isOffRoute, true);
});

test('best-lap ghost saves fastest path only and interpolates position and wrapped heading', () => {
  const bag = new Map<string, string>();
  const store = {
    getItem: (k: string) => bag.get(k) ?? null,
    setItem: (k: string, v: string) => {
      bag.set(k, v);
    },
    removeItem: (k: string) => {
      bag.delete(k);
    },
  };

  assert.equal(loadBestLapGhost(store), null);

  const slowSamples = [
    { t: 0, x: -170, z: -49, heading: Math.PI - 0.1 },
    { t: 1.0, x: -130, z: -49, heading: -Math.PI + 0.1 },
  ];
  const firstSave = saveBestLapGhost(
    {
      lapTimeSeconds: 62.4,
      presetId: 'rally',
      vehicleName: 'Safari Rally GT',
      samples: slowSamples,
    },
    store,
  );
  assert.equal(firstSave.saved, true);
  assert.equal(loadBestLapGhost(store)?.lapTimeSeconds, 62.4);

  // Slower lap does NOT overwrite best ghost
  const slowerAttempt = saveBestLapGhost(
    {
      lapTimeSeconds: 68.9,
      presetId: 'nganya',
      vehicleName: 'Nganya 111 Turbo',
      samples: [
        { t: 0, x: 0, z: 0, heading: 0 },
        { t: 1, x: 10, z: 0, heading: 0 },
      ],
    },
    store,
  );
  assert.equal(slowerAttempt.saved, false);
  assert.equal(loadBestLapGhost(store)?.lapTimeSeconds, 62.4);

  // Faster lap DOES replace best ghost
  const fasterAttempt = saveBestLapGhost(
    {
      lapTimeSeconds: 51.25,
      presetId: 'safari',
      vehicleName: 'Savannah V8',
      samples: slowSamples,
    },
    store,
  );
  assert.equal(fasterAttempt.saved, true);
  const loaded = loadBestLapGhost(store)!;
  assert.equal(loaded.lapTimeSeconds, 51.25);

  // Interpolation at midpoint t=0.5 wraps heading smoothly across ±PI -> ~±PI instead of 0
  const midPose = sampleGhostPoseAtTime(loaded.samples, 0.5)!;
  assert.ok(Math.abs(midPose.x - -150) < 0.05);
  assert.ok(Math.abs(Math.abs(midPose.heading) - Math.PI) < 0.05, 'wraps across ±PI via shortest arc');

  clearBestLapGhost(store);
  assert.equal(loadBestLapGhost(store), null);
});

test('dynamic weather cycles clear -> rainy -> foggy -> clear and alters visibility and track grip', () => {
  assert.equal(cycleWeatherCondition('clear'), 'rainy');
  assert.equal(cycleWeatherCondition('rainy'), 'foggy');
  assert.equal(cycleWeatherCondition('foggy'), 'clear');

  const clearP = getWeatherProfile('clear');
  const rainP = getWeatherProfile('rainy');
  const fogP = getWeatherProfile('foggy');

  assert.ok(rainP.gripMultiplier < clearP.gripMultiplier, 'rain reduces track grip');
  assert.ok(rainP.brakeMultiplier < clearP.brakeMultiplier, 'rain lengthens braking distance');
  assert.ok(fogP.visibilityMeters < rainP.visibilityMeters && rainP.visibilityMeters < clearP.visibilityMeters, 'fog reduces visibility sharpest');
  assert.ok(fogP.fogDensity > rainP.fogDensity && rainP.fogDensity > clearP.fogDensity, 'fog density scales inversely with visibility');
  assert.equal(rainP.rainIntensity, 1);

  // Physics braking comparison: dry road stops shorter than wet road
  const dryCar = createInitialPlayerState('rally');
  const wetCar = createInitialPlayerState('rally');
  dryCar.vx = 32;
  wetCar.vx = 32;
  const brakeOnly = {
    throttle: false,
    brake: true,
    left: false,
    right: false,
    drift: false,
    boost: false,
  };
  for (let i = 0; i < 20; i++) {
    stepVehiclePhysics(dryCar, brakeOnly, 0.03, ALL_OBSTACLE_COLLIDERS, undefined, 'clear');
    stepVehiclePhysics(wetCar, brakeOnly, 0.03, ALL_OBSTACLE_COLLIDERS, undefined, 'rainy');
  }
  assert.ok(dryCar.kmh < wetCar.kmh, 'clear asphalt decelerates faster than wet rainy asphalt');

  // Cornering lateral grip comparison: rain generates more lateral slip / lower grip
  const dryTurn = createInitialPlayerState('rally');
  const wetTurn = createInitialPlayerState('rally');
  dryTurn.vx = 30;
  wetTurn.vx = 30;
  dryTurn.vz = 6; // initial lateral slip
  wetTurn.vz = 6;
  const turnInput = { ...brakeOnly, brake: false, throttle: true, right: true };
  for (let i = 0; i < 10; i++) {
    stepVehiclePhysics(dryTurn, turnInput, 0.03, ALL_OBSTACLE_COLLIDERS, undefined, 'clear');
    stepVehiclePhysics(wetTurn, turnInput, 0.03, ALL_OBSTACLE_COLLIDERS, undefined, 'rainy');
  }
  const dryHeadingTravel = Math.abs(dryTurn.heading - Math.PI / 2);
  const wetHeadingTravel = Math.abs(wetTurn.heading - Math.PI / 2);
  assert.ok(wetHeadingTravel < dryHeadingTravel, 'rain reduces steering cornering bite vs clear dry asphalt');
});

test('timed Nitrous boost surges speed for 3.5s, enforces 6.0s cooldown, and re-arms ready state', () => {
  const nitroCar = createInitialPlayerState('rally');
  const normalCar = createInitialPlayerState('rally');
  nitroCar.x = -120;
  normalCar.x = -120;
  assert.equal(nitroCar.nitroPhase, 'ready');

  const idle = {
    throttle: false,
    brake: false,
    left: false,
    right: false,
    drift: false,
    boost: false,
  };

  // Single-frame trigger while ready activates the 3.5s Nitrous surge even without holding throttle
  stepVehiclePhysics(nitroCar, { ...idle, boost: true }, 0.05);
  stepVehiclePhysics(normalCar, { ...idle, throttle: true }, 0.05);
  assert.equal(nitroCar.nitroPhase, 'active');
  assert.equal(nitroCar.isBoosting, true);
  assert.ok(nitroCar.nitroTimer > 3.3 && nitroCar.nitroTimer <= NITRO_ACTIVE_DURATION);

  // Advance ~2.0s during active Nitrous surge
  for (let i = 0; i < 40; i++) {
    stepVehiclePhysics(nitroCar, idle, 0.05);
    stepVehiclePhysics(normalCar, { ...idle, throttle: true }, 0.05);
  }
  assert.equal(nitroCar.nitroPhase, 'active');
  assert.equal(nitroCar.isBoosting, true);
  assert.ok(nitroCar.kmh > normalCar.kmh + 15, 'Nitrous surge outperforms regular full throttle');

  // Advance past remaining ~1.55s to cross 3.5s active boundary -> enters 6.0s cooldown
  for (let i = 0; i < 32; i++) {
    stepVehiclePhysics(nitroCar, idle, 0.05);
  }
  assert.equal(nitroCar.nitroPhase, 'cooldown');
  assert.equal(nitroCar.isBoosting, false);
  assert.ok(nitroCar.nitroTimer > 5.0 && nitroCar.nitroTimer <= NITRO_COOLDOWN_DURATION);

  // Attempting to re-trigger boost during cooldown is ignored
  stepVehiclePhysics(nitroCar, { ...idle, boost: true }, 0.05);
  assert.equal(nitroCar.nitroPhase, 'cooldown');
  assert.equal(nitroCar.isBoosting, false);

  // Advance through full 6.0s cooldown -> returns to ready (100%)
  for (let i = 0; i < 122; i++) {
    stepVehiclePhysics(nitroCar, idle, 0.05);
  }
  assert.equal(nitroCar.nitroPhase, 'ready');
  assert.equal(nitroCar.nitro, 100);
});

test('finish line detection, stopping rollout, final sprint direction identifier, wrong-way alert, and rival finish work cleanly', () => {
  // Checkered Finish Line zone & crossing checks (including high-speed Nitrous pass-through)
  assert.equal(isAtFinishLine(FINISH_LINE.x, FINISH_LINE.z), true);
  assert.equal(isAtFinishLine(PLAYER_SPAWN.x, PLAYER_SPAWN.z), false);
  assert.equal(isApproachingFinishLine(FINISH_LINE.x, FINISH_LINE.z + 70), true);
  assert.equal(
    hasCrossedFinishLine(FINISH_LINE.x, FINISH_LINE.z + 6, FINISH_LINE.x, FINISH_LINE.z - 6),
    true,
  );

  // Real Finish Line stop physics smoothly brings a 200+ km/h car to 0 km/h and gear 'N'
  const stoppingCar = createInitialPlayerState('rally');
  stoppingCar.heading = 0; // Northbound
  stoppingCar.vx = 0;
  stoppingCar.vz = -56; // ~201 km/h
  stoppingCar.speed = 56;
  stoppingCar.kmh = 202;
  stoppingCar.isBoosting = true;
  stoppingCar.isDrifting = true;

  let stopped = false;
  for (let i = 0; i < 120; i++) {
    stopped = stepFinishLineStop(stoppingCar, 0.03);
    if (stopped) break;
  }
  assert.equal(stopped, true, 'car completes ABS stopping rollout after crossing finish line');
  assert.equal(stoppingCar.kmh, 0);
  assert.equal(stoppingCar.speed, 0);
  assert.equal(stoppingCar.gear, 'N');
  assert.equal(stoppingCar.rpm, 950);
  assert.equal(stoppingCar.isBoosting, false);
  assert.equal(stoppingCar.isDrifting, false);

  // Starting grid on Kenyatta Ave is directly on-route (never false OFF ROUTE)
  const spawnHint = getCircuitNextTurnHint(PLAYER_SPAWN.x, PLAYER_SPAWN.z, PLAYER_SPAWN.heading, 0);
  assert.equal(spawnHint.isOffRoute, false);
  assert.equal(spawnHint.isWrongWay, false);

  // Wrong-way detection when facing opposite to Kenyatta Ave race flow (West = -PI/2 instead of East = +PI/2)
  const wrongWayHint = getCircuitNextTurnHint(-220, -77, -Math.PI / 2, 0);
  assert.equal(wrongWayHint.isWrongWay, true);
  assert.equal(wrongWayHint.direction, 'BEHIND');

  // After clearing all 6 checkpoints, circuit turn hint routes straight to the Uhuru Hwy Finish Line
  const finalSprintHint = getCircuitNextTurnHint(-152, 28, 0, 6);
  assert.match(finalSprintHint.streetName, /FINISH LINE/);
  assert.equal(finalSprintHint.direction, 'AHEAD');
  assert.equal(finalSprintHint.isWrongWay, false);

  // Active circuit leg ranges partition cleanly per checkpoint
  const leg0 = getActiveCircuitLegRange(0);
  const legFinish = getActiveCircuitLegRange(6);
  assert.equal(leg0.startIdx, 0);
  assert.ok(legFinish.endIdx > leg0.endIdx);

  // Rivals crossing Finish Line after checkpoint 6 mark finished
  const rivals = createRivalRacers();
  const player = createInitialPlayerState('rally');
  rivals[0].checkpointsCleared = 6;
  rivals[0].waypointIdx = 22; // Finish Line waypoint index
  rivals[0].x = FINISH_LINE.x;
  rivals[0].z = FINISH_LINE.z + 2;
  stepRivalRacers(rivals, player, 54.2, 0.05);
  assert.equal(rivals[0].finished, true);
  assert.equal(rivals[0].finishTime, 54.2);

  // Player closer to Finish Line beats rival still further back on checkpoint 6
  const standing = computePlayerRacePosition(FINISH_LINE.x, FINISH_LINE.z + 10, 6, rivals);
  assert.equal(standing.position, 2, '1 finished rival ahead, player ahead of other rivals');
});

test('expanded city spacing lengthens racing blocks and AI rivals show human imperfections', () => {
  const uhuru = NAIROBI_STREETS.find((s) => s.id === 'uhuru-hwy')!;
  const moi = NAIROBI_STREETS.find((s) => s.id === 'moi-ave')!;
  const kenyatta = NAIROBI_STREETS.find((s) => s.id === 'kenyatta-ave')!;
  const haile = NAIROBI_STREETS.find((s) => s.id === 'haile-selassie')!;
  assert.ok(Math.abs(moi.coord - uhuru.coord) >= 220, 'wider E-W spacing between major avenues');
  assert.ok(Math.abs(haile.coord - kenyatta.coord) >= 240, 'longer N-S racing blocks between avenues');

  // Simulate corner approach for rivals and verify imperfect mistake/overshoot behavior activates
  const rivals = createRivalRacers();
  const player = createInitialPlayerState('rally');
  player.x = -350;
  player.z = -350;

  rivals[1].x = 68;
  rivals[1].z = -77;
  rivals[1].heading = Math.PI / 2;
  rivals[1].speed = 46;
  rivals[1].waypointIdx = 3; // Moi Ave turn corner
  rivals[1].mistakeCooldown = 0;

  let sawMistake = false;
  for (let i = 0; i < 40; i++) {
    stepRivalRacers(rivals, player, 10 + i * 0.05, 0.05);
    if (rivals[1].mistakeTimer > 0) {
      sawMistake = true;
      break;
    }
  }
  assert.equal(sawMistake, true, 'rivals occasionally overshoot sharp corners instead of robotic perfection');
});

test('matatu traffic spawns prominently, weaves to overtake slower vehicles, and triggers obstacle avoidance', () => {
  const fleet = createTrafficFleet();
  const matatus = fleet.filter((a) => a.archetype === 'matatu');
  assert.ok(matatus.length >= 10, 'spawns abundant matatus across Nairobi road paths');
  assert.ok(
    matatus.every((m) => Boolean(m.routeNumber) && m.laneOffset === 0),
    'every matatu carries an authentic Nairobi route number',
  );

  // Verify matatu weaves laterally around a slower vehicle directly ahead in its lane
  const fastMatatu = { ...matatus[0], streetId: 'kenyatta', axis: 'ew' as const, dir: 1 as const, laneCoord: -50, laneOffset: 0, progress: -20, baseSpeed: 22, currentSpeed: 20, stopTimer: 0 };
  const slowBus = { ...fleet.find((a) => a.archetype === 'cityhoppa')!, streetId: 'kenyatta', axis: 'ew' as const, dir: 1 as const, laneCoord: -50, laneOffset: 0, progress: -8, baseSpeed: 10, currentSpeed: 10 };
  const player = createInitialPlayerState('rally');
  const sig = createSignalPhase();
  sig.state = 'ew-green';
  stepTrafficFleet([fastMatatu, slowBus], sig, player, 0.05);
  assert.ok(Math.abs(fastMatatu.laneOffset) > 0.05, 'matatu weaves laterally to overtake slower bus ahead');

  // Verify detectForwardObstacle flags approaching matatu and picks optimal dodge direction
  player.x = -60;
  player.z = -49;
  player.heading = Math.PI / 2; // Eastbound (+X)
  player.vx = 32;
  player.vz = 0;
  player.speed = 32;
  const matatuAhead = {
    ...matatus[0],
    x: -44,
    z: -48.1, // Slightly right (+Z) of player center line
    heading: Math.PI / 2,
    currentSpeed: 12,
  };
  const alert = detectForwardObstacle(player, [matatuAhead]);
  assert.ok(alert !== null, 'detects encroaching matatu in forward road corridor');
  assert.match(alert.label, /MATATU/);
  assert.equal(alert.avoidSide, 'LEFT', 'recommends dodging opposite the matatu offset');
  assert.equal(alert.severity, 'critical');

  // Verify AI rival obstacle avoidance steers laterally away from blocking matatu
  const steerRes = computeObstacleAvoidanceSteer(-60, -49, Math.PI / 2, 35, [matatuAhead]);
  assert.ok(steerRes.steerOffsetRad < 0, 'AI steers left (-rad) when matatu sits slightly right ahead');

  const rivals = createRivalRacers();
  const rivalStartHeading = rivals[0].heading;
  rivals[0].x = -60;
  rivals[0].z = -49;
  rivals[0].speed = 35;
  stepRivalRacers(rivals, player, 5.0, 0.05, [matatuAhead]);
  assert.notEqual(rivals[0].heading, rivalStartHeading, 'rival racer actively adjusts heading around matatu');
});

test('pedestrian crowd populates KICC and landmark sidewalks clear of buildings and sidesteps approaching cars', () => {
  const crowd = createPedestrianCrowd();
  const kiccPeds = crowd.filter((p) => p.landmarkId === 'kicc');
  assert.ok(kiccPeds.length >= 12, 'concentrates lively pedestrian foot traffic on KICC sidewalks');
  assert.ok(crowd.length >= 24, 'populates downtown CBD landmark sidewalks');

  // Every spawned pedestrian starts outside every static CBD building collider
  for (const p of crowd) {
    assert.equal(
      isPointInsideBuilding(p.x, p.z, 0.5),
      false,
      `pedestrian ${p.id} (${p.x}, ${p.z}) must stand clear of buildings`,
    );
  }

  // Advance crowd for 10 seconds with idle far-off player and verify gait sync, turnaround, & building clearance
  const farPlayer = { x: -200, z: -49 };
  const samplePed = kiccPeds[0];
  const initialProgress = samplePed.progress;
  const initialPhase = samplePed.walkPhase;
  for (let i = 0; i < 200; i++) {
    stepPedestrianCrowd(crowd, farPlayer, 0.05);
  }
  assert.notEqual(samplePed.progress, initialProgress, 'pedestrian walks along sidewalk corridor');
  assert.ok(samplePed.walkPhase > initialPhase + 10, 'walk gait phase advances proportionally with distance');
  for (const p of crowd) {
    assert.equal(isPointInsideBuilding(p.x, p.z, 0.4), false, `walking pedestrian ${p.id} stays clear of buildings`);
  }

  // Verify turnaround at corridor boundary
  const boundPed = { ...kiccPeds[0], dir: 1 as const, progress: kiccPeds[0].maxBound - 0.02, lateralDodge: 0 };
  stepPedestrianCrowd([boundPed], farPlayer, 0.05);
  assert.equal(boundPed.dir, -1, 'pedestrian reverses cleanly at sidewalk corridor endpoint');

  // Verify lateral sidestep away from encroaching player vehicle near sidewalk
  const curbPed = { ...kiccPeds[1], axis: 'ns' as const, fixedCoord: -39, x: -39, z: 0, progress: 0, lateralDodge: 0 };
  const encroachingCar = { x: -41, z: 0 }; // Vehicle approaching from left (-X)
  for (let i = 0; i < 12; i++) {
    stepPedestrianCrowd([curbPed], encroachingCar, 0.05);
  }
  assert.ok(curbPed.lateralDodge > 0.5, 'pedestrian sidesteps rightward (+X) clear of approaching bumper on left');
});

test('autonomous road traffic turns smoothly at intersections, avoids roundabout islands, and yields to pedestrians', () => {
  const fleet = createTrafficFleet();
  const signal = createSignalPhase();
  const player = createInitialPlayerState('rally');
  player.x = -230;
  player.z = 260; // Park player clear of traffic flow

  const initialPos = new Map(fleet.map((a) => [a.id, { x: a.x, z: a.z }]));
  let maxSingleStepJump = 0;

  // Simulate 25 seconds of city driving so multiple autonomous vehicles traverse junctions & roundabouts
  for (let step = 0; step < 500; step++) {
    stepSignalPhase(signal, 0.05);
    stepTrafficFleet(fleet, signal, player, 0.05);

    for (const a of fleet) {
      const prev = initialPos.get(a.id)!;
      const jump = Math.hypot(a.x - prev.x, a.z - prev.z);
      if (jump > maxSingleStepJump) maxSingleStepJump = jump;
      prev.x = a.x;
      prev.z = a.z;

      // No autonomous vehicle should penetrate any landscaped roundabout central island
      for (const rb of NAIROBI_ROUNDABOUTS) {
        const dist = Math.hypot(a.x - rb.x, a.z - rb.z);
        assert.ok(
          dist >= rb.islandRadius + 1.0,
          `${a.id} clipped roundabout ${rb.id} island (dist=${dist.toFixed(2)}, min=${rb.islandRadius + 1.0})`,
        );
      }
    }
  }

  assert.ok(maxSingleStepJump < 2.2, `autonomous vehicles move continuously without teleport jumps (max jump=${maxSingleStepJump.toFixed(2)}m)`);
  const totalTurnsCompleted = fleet.reduce((sum, a) => sum + (a.turnsCompleted || 0), 0);
  assert.ok(totalTurnsCompleted >= 3, `autonomous fleet navigates intersection turns onto cross streets (completed=${totalTurnsCompleted})`);

  // Verify pedestrian crosswalk yielding: an autonomous taxi approaching a crossing pedestrian brakes to a stop
  const taxi = {
    ...fleet.find((a) => a.archetype === 'saloon')!,
    streetId: 'city-hall-way',
    axis: 'ew' as const,
    dir: 1 as const,
    laneCoord: 51.2,
    laneOffset: 0,
    progress: -60,
    x: -60,
    z: 51.2,
    heading: Math.PI / 2,
    baseSpeed: 16,
    currentSpeed: 14,
    activeTurn: null,
    plannedTurn: null,
    turnSignal: 'none' as const,
  };
  const crossingPed = {
    ...createPedestrianCrowd()[0],
    x: -51,
    z: 51.3,
  };
  const greenSignal = createSignalPhase();
  greenSignal.state = 'ew-green';
  stepTrafficFleet([taxi], greenSignal, player, 0.05, [crossingPed]);
  assert.equal(taxi.braking, true, 'autonomous vehicle brakes when pedestrian occupies forward lane');
  assert.ok(taxi.currentSpeed < 14, 'autonomous vehicle decelerates for pedestrian ahead');
});

test('circular speedometer gauge computes clamped angles, SVG arc paths, and smooth needle interpolation', () => {
  const idle = computeSpeedGaugeMetrics(0, 950, false);
  assert.equal(idle.speedAngleDeg, GAUGE_MIN_DEG);
  assert.equal(idle.isRedline, false);
  assert.equal(describeGaugeArc(100, 100, 84, GAUGE_MIN_DEG, idle.speedAngleDeg), '');

  const mid = computeSpeedGaugeMetrics(160, 5200, false);
  assert.equal(mid.speedRatio, 0.5);
  assert.equal(mid.speedAngleDeg, GAUGE_MIN_DEG + GAUGE_SWEEP_DEG * 0.5);
  const midArc = describeGaugeArc(100, 100, 84, GAUGE_MIN_DEG, mid.speedAngleDeg);
  assert.match(midArc, /^M .* A 84 84 0 0 1 /);

  const nitroRedline = computeSpeedGaugeMetrics(360, 8400, true);
  assert.equal(nitroRedline.clampedKmh, GAUGE_MAX_KMH);
  assert.equal(nitroRedline.isRedline, true);
  assert.equal(nitroRedline.isHighRpmShift, true);
  assert.equal(nitroRedline.accentColor, '#38bdf8');
  const fullArc = describeGaugeArc(100, 100, 84, GAUGE_MIN_DEG, nitroRedline.speedAngleDeg);
  assert.match(fullArc, /^M .* A 84 84 0 1 1 /, 'sweep > 180 deg sets SVG large-arc flag to 1');

  let val = 0;
  for (let i = 0; i < 30; i++) {
    val = smoothGaugeValue(val, 180, 0.016, 18);
  }
  assert.ok(val > 170 && val <= 180, 'exponential needle smoothing tracks speed cleanly without overshoot');

  // Engine RPM telemetry resolution: uses live canvas RPM when available, or estimates gear-stepped revs from speed
  const liveRpm = resolveTargetRpm(95, 5850);
  assert.equal(liveRpm.fromTelemetry, true);
  assert.equal(liveRpm.rpm, 5850);
  assert.equal(computeSpeedGaugeMetrics(95, liveRpm.rpm, false).rpmAccentColor, '#fbbf24');

  const derivedIdle = resolveTargetRpm(0, undefined);
  assert.equal(derivedIdle.fromTelemetry, false);
  assert.equal(derivedIdle.rpm, 950);

  const derivedHigh = resolveTargetRpm(140, undefined);
  assert.equal(derivedHigh.fromTelemetry, false);
  assert.ok(derivedHigh.rpm > 3500 && derivedHigh.rpm <= 8500);
});

test('gear indicator dynamically reflects RPM telemetry and triggers optimal shift point flags', () => {
  const idle = computeGearIndicatorMetrics({ kmh: 0, rpm: 950, telemetryGear: 'N' });
  assert.equal(idle.gear, 'N');
  assert.equal(idle.fromTelemetry, true);
  assert.equal(idle.shiftZone, 'idle');
  assert.equal(idle.isOptimalShift, false);
  assert.equal(idle.litSegments, 0);
  assert.equal(idle.promptLabel, 'IDLE');

  const cruise = computeGearIndicatorMetrics({ kmh: 62, rpm: 4900, telemetryGear: '2' });
  assert.equal(cruise.gear, '2');
  assert.equal(cruise.shiftZone, 'powerband');
  assert.equal(cruise.isOptimalShift, false);
  assert.equal(cruise.litSegments, 2);
  assert.equal(cruise.promptLabel, 'DRIVE');

  const optimal = computeGearIndicatorMetrics({
    kmh: 72,
    rpm: GAUGE_OPTIMAL_SHIFT_RPM + 250,
    telemetryGear: '2',
  });
  assert.equal(optimal.gear, '2');
  assert.equal(optimal.shiftZone, 'optimal');
  assert.equal(optimal.isOptimalShift, true);
  assert.equal(optimal.isRedlineShift, false);
  assert.equal(optimal.litSegments, 4);
  assert.equal(optimal.promptLabel, 'SHIFT');

  const redline = computeGearIndicatorMetrics({ kmh: 115, rpm: 7850, telemetryGear: '3' });
  assert.equal(redline.gear, '3');
  assert.equal(redline.shiftZone, 'redline');
  assert.equal(redline.isOptimalShift, true);
  assert.equal(redline.isRedlineShift, true);
  assert.equal(redline.litSegments, 5);
  assert.equal(redline.promptLabel, 'SHIFT');

  const topGearLimit = computeGearIndicatorMetrics({ kmh: 240, rpm: 7900, telemetryGear: '6' });
  assert.equal(topGearLimit.gear, '6');
  assert.equal(topGearLimit.isOptimalShift, true);
  assert.equal(topGearLimit.promptLabel, 'LIMIT');

  const reverse = computeGearIndicatorMetrics({ kmh: 18, rpm: 3200, telemetryGear: 'R' });
  assert.equal(reverse.gear, 'R');
  assert.equal(reverse.isOptimalShift, false);
  assert.equal(reverse.promptLabel, 'REV');

  const derived = computeGearIndicatorMetrics({ kmh: 125, rpm: undefined, telemetryGear: undefined });
  assert.equal(derived.fromTelemetry, false);
  assert.equal(derived.gear, '4');
  assert.equal(derived.gearRatioLabel, '1.18:1');

  // Gear ratio and engine power efficiency from speed & throttle telemetry
  assert.equal(idle.gearRatioLabel, '—');
  assert.equal(idle.engineEfficiencyPct, 0);
  assert.equal(idle.efficiencyLabel, 'IDLE');

  const peakDrive = computeGearIndicatorMetrics({
    kmh: 58,
    rpm: 5200,
    telemetryGear: '2',
    throttle: true,
    isBraking: false,
  });
  assert.equal(peakDrive.gearRatioLabel, '2.18:1');
  assert.ok(peakDrive.engineEfficiencyPct >= 88, 'mid-band throttle drive hits peak efficiency');
  assert.equal(peakDrive.efficiencyLabel, 'PEAK');

  const coastDrive = computeGearIndicatorMetrics({
    kmh: 58,
    rpm: 5200,
    telemetryGear: '2',
    throttle: false,
    isBraking: false,
  });
  assert.equal(coastDrive.efficiencyLabel, 'COAST');
  assert.ok(
    coastDrive.engineEfficiencyPct < peakDrive.engineEfficiencyPct,
    'coasting off throttle lowers power efficiency vs active throttle',
  );

  const brakeDrive = computeGearIndicatorMetrics({
    kmh: 58,
    rpm: 3800,
    telemetryGear: '2',
    throttle: false,
    isBraking: true,
  });
  assert.equal(brakeDrive.efficiencyLabel, 'BRAKE');
  assert.ok(brakeDrive.engineEfficiencyPct < coastDrive.engineEfficiencyPct);
});
