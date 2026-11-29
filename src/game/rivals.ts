import {
  CIRCUIT_CHECKPOINT_IDS,
  CIRCUIT_RACING_WAYPOINTS,
  FINISH_LINE_LANDMARK,
  NAIROBI_LANDMARKS,
  PLAYER_SPAWN,
  getActiveCircuitLegRange,
  getStreetNameAt,
  normalizeAngle,
} from './nairobiMap';
import type { PlayerVehicleState } from './physics';
import { computeObstacleAvoidanceSteer, type TrafficAgent } from './traffic';

export interface RivalRacer {
  id: string;
  name: string;
  carLabel: string;
  primaryColor: number;
  accentColor: number;
  plate: string;
  x: number;
  z: number;
  vx: number;
  vz: number;
  heading: number;
  speed: number;
  maxSpeed: number;
  accel: number;
  waypointIdx: number;
  checkpointsCleared: number;
  finished: boolean;
  finishTime: number | null;
  laneBias: number;
  /** Humanizing racing imperfections so rivals aren't robotic metronomes */
  skill: number;
  pacePhase: number;
  wanderPhase: number;
  mistakeTimer: number;
  mistakeCooldown: number;
  overshootSide: number;
  isBraking: boolean;
  isBoosting: boolean;
  wheelSpin: number;
}

export interface RaceStandingEntry {
  id: string;
  name: string;
  isPlayer: boolean;
  checkpointsCleared: number;
  distToNext: number;
  finished: boolean;
  finishTime: number | null;
}

export type RelativeDirection = 'AHEAD' | 'LEFT' | 'RIGHT' | 'BEHIND';

export interface RivalDirectionTracker {
  id: string;
  shortName: string;
  color: string;
  distanceMeters: number;
  bearingDeltaRad: number;
  directionLabel: RelativeDirection;
  streetName: string;
  checkpointsCleared: number;
  isAheadInRace: boolean;
  isLeader: boolean;
}

export interface CircuitTurnHint {
  direction: RelativeDirection;
  streetName: string;
  distanceMeters: number;
  bearingDeltaRad: number;
  isWrongWay: boolean;
  isOffRoute: boolean;
  targetPoint: { x: number; z: number };
}

const RIVAL_ROSTER: Array<{
  id: string;
  name: string;
  carLabel: string;
  primaryColor: number;
  accentColor: number;
  plate: string;
  maxSpeed: number;
  accel: number;
  laneBias: number;
  skill: number;
  pacePhase: number;
  wanderPhase: number;
  gridOffsetX: number;
  gridOffsetZ: number;
}> = [
  {
    id: 'rival-1',
    name: 'Wanjiku · Westlands GT',
    carLabel: 'Westlands Apex GT',
    primaryColor: 0x2563eb,
    accentColor: 0xf8fafc,
    plate: 'KDK 777R',
    maxSpeed: 54.5,
    accel: 37,
    laneBias: -2.4,
    skill: 0.94,
    pacePhase: 0.4,
    wanderPhase: 1.1,
    gridOffsetX: 12,
    gridOffsetZ: -2.8,
  },
  {
    id: 'rival-2',
    name: 'Omondi · Mombasa Turbo',
    carLabel: 'Mombasa Midnight Evo',
    primaryColor: 0xdc2626,
    accentColor: 0x111827,
    plate: 'KDJ 404M',
    maxSpeed: 53,
    accel: 35.5,
    laneBias: 2.2,
    skill: 0.90,
    pacePhase: 2.1,
    wanderPhase: 2.8,
    gridOffsetX: 7,
    gridOffsetZ: 3.5,
  },
  {
    id: 'rival-3',
    name: 'Kamau · Ngong Hill WRX',
    carLabel: 'Ngong Stage Rally',
    primaryColor: 0x7c3aed,
    accentColor: 0xfacc15,
    plate: 'KDH 088N',
    maxSpeed: 51.5,
    accel: 34.5,
    laneBias: -1.3,
    skill: 0.88,
    pacePhase: 3.7,
    wanderPhase: 0.6,
    gridOffsetX: 2,
    gridOffsetZ: -3.4,
  },
  {
    id: 'rival-4',
    name: 'Achieng · Thika Supra',
    carLabel: 'Thika Superhighway',
    primaryColor: 0x0d9488,
    accentColor: 0xf97316,
    plate: 'KDN 237T',
    maxSpeed: 50,
    accel: 33.5,
    laneBias: 1.7,
    skill: 0.85,
    pacePhase: 5.0,
    wanderPhase: 4.2,
    gridOffsetX: 4,
    gridOffsetZ: 2.8,
  },
];

export function createRivalRacers(): RivalRacer[] {
  return RIVAL_ROSTER.map((r, i) => ({
    id: r.id,
    name: r.name,
    carLabel: r.carLabel,
    primaryColor: r.primaryColor,
    accentColor: r.accentColor,
    plate: r.plate,
    x: PLAYER_SPAWN.x + r.gridOffsetX,
    z: PLAYER_SPAWN.z + r.gridOffsetZ,
    vx: 0,
    vz: 0,
    heading: PLAYER_SPAWN.heading,
    speed: 0,
    maxSpeed: r.maxSpeed,
    accel: r.accel,
    waypointIdx: 0,
    checkpointsCleared: 0,
    finished: false,
    finishTime: null,
    laneBias: r.laneBias,
    skill: r.skill,
    pacePhase: r.pacePhase,
    wanderPhase: r.wanderPhase,
    mistakeTimer: 0,
    mistakeCooldown: 4.5 + i * 2.2,
    overshootSide: i % 2 === 0 ? 1 : -1,
    isBraking: false,
    isBoosting: false,
    wheelSpin: 0,
  }));
}

export function stepRivalRacers(
  rivals: RivalRacer[],
  player: PlayerVehicleState,
  elapsedTime: number,
  dt: number,
  traffic: readonly TrafficAgent[] = [],
): { playerCollisionImpact: number } {
  const clampedDt = Math.min(Math.max(dt, 0), 0.05);
  let playerCollisionImpact = 0;

  for (let i = 0; i < rivals.length; i++) {
    const r = rivals[i];
    if (r.finished) {
      r.isBraking = r.speed > 1.2;
      r.isBoosting = false;
      r.speed *= Math.exp(-2.4 * clampedDt);
      if (r.speed < 0.25) r.speed = 0;
      r.x += Math.sin(r.heading) * r.speed * clampedDt;
      r.z += -Math.cos(r.heading) * r.speed * clampedDt;
      r.wheelSpin += r.speed * clampedDt * 2.4;
      continue;
    }

    const wp = CIRCUIT_RACING_WAYPOINTS[r.waypointIdx];
    const nextWp = CIRCUIT_RACING_WAYPOINTS[(r.waypointIdx + 1) % CIRCUIT_RACING_WAYPOINTS.length];

    // Lateral racing line with natural human wander + occasional corner-entry overshoot
    const segDx = nextWp.x - wp.x;
    const segDz = nextWp.z - wp.z;
    const segLen = Math.max(1, Math.hypot(segDx, segDz));
    const perpX = -segDz / segLen;
    const perpZ = segDx / segLen;

    const lateralWander = Math.sin(elapsedTime * 0.85 + r.wanderPhase) * 1.55;
    const overshootOffset = r.mistakeTimer > 0 ? r.overshootSide * 3.4 * Math.min(1, r.mistakeTimer) : 0;
    const effectiveLaneOffset = r.laneBias + lateralWander + overshootOffset;

    const targetX = wp.x + perpX * effectiveLaneOffset;
    const targetZ = wp.z + perpZ * effectiveLaneOffset;

    const dx = targetX - r.x;
    const dz = targetZ - r.z;
    const dist = Math.hypot(dx, dz);

    // Advance waypoint / checkpoint / Finish Line
    if (dist < 17) {
      if (wp.checkpointId) {
        const expectedCp = CIRCUIT_CHECKPOINT_IDS[r.checkpointsCleared];
        if (wp.checkpointId === expectedCp) {
          r.checkpointsCleared++;
        }
      } else if (wp.isFinishLine && r.checkpointsCleared >= CIRCUIT_CHECKPOINT_IDS.length) {
        r.finished = true;
        r.finishTime = elapsedTime;
      }
      if (!r.finished) {
        r.waypointIdx = (r.waypointIdx + 1) % CIRCUIT_RACING_WAYPOINTS.length;
      }
    }

    // Dynamic obstacle avoidance around Matatus & CBD traffic (less perfect near dense traffic)
    const avoidance =
      traffic.length > 0
        ? computeObstacleAvoidanceSteer(r.x, r.z, r.heading, r.speed, traffic)
        : { steerOffsetRad: 0, speedScale: 1.0 };

    const desiredHeading = normalizeAngle(Math.atan2(dx, -dz) + avoidance.steerOffsetRad);
    const angleErr = normalizeAngle(desiredHeading - r.heading);

    // Periodic realistic corner-entry braking/apex overshoot mistake when attacking sharp corners
    if (r.mistakeTimer > 0) {
      r.mistakeTimer = Math.max(0, r.mistakeTimer - clampedDt);
    } else {
      r.mistakeCooldown = Math.max(0, r.mistakeCooldown - clampedDt);
      if (
        r.mistakeCooldown <= 0 &&
        Math.abs(angleErr) > 0.48 &&
        r.speed > 34
      ) {
        r.mistakeTimer = 1.05 + (1 - r.skill) * 2.2;
        r.mistakeCooldown = 7.5 + r.skill * 6.5;
        r.overshootSide = angleErr >= 0 ? -1 : 1; // Drifts slightly wide to outside of turn
      }
    }

    const turnAuthority = r.mistakeTimer > 0 ? 3.55 : 4.2 + r.skill * 0.7;
    const maxTurnRate = (2.6 + r.skill * 0.45) * clampedDt;
    const turnStep = Math.max(-maxTurnRate, Math.min(maxTurnRate, angleErr * turnAuthority * clampedDt));
    r.heading = normalizeAngle(r.heading + turnStep);

    // Human pace ebb & flow + late corner braking + overshoot scrubbing
    const paceWave = 0.89 + 0.08 * Math.sin(elapsedTime * 0.42 + r.pacePhase);
    const cornerCap = wp.maxSpeed ?? r.maxSpeed;
    const sharpTurnCap = Math.abs(angleErr) > 0.55 ? (r.mistakeTimer > 0 ? 31 : 26) : cornerCap;
    const cornerScrub = Math.abs(angleErr) > 0.7 ? 0.86 : 1.0;
    const targetSpeed =
      Math.min(r.maxSpeed * paceWave, sharpTurnCap) *
      avoidance.speedScale *
      cornerScrub;

    r.isBraking = r.speed > targetSpeed + 4.5;
    r.isBoosting =
      !r.isBraking &&
      r.mistakeTimer <= 0 &&
      avoidance.speedScale > 0.95 &&
      r.speed > 43 &&
      Math.abs(angleErr) < 0.09 &&
      paceWave > 0.92;

    const accelRate = r.isBraking ? 34 : r.accel * (r.isBoosting ? 1.11 : 0.96);
    if (r.speed < targetSpeed) {
      r.speed = Math.min(targetSpeed, r.speed + accelRate * clampedDt);
    } else {
      r.speed = Math.max(targetSpeed, r.speed - accelRate * clampedDt);
    }

    r.vx = Math.sin(r.heading) * r.speed;
    r.vz = -Math.cos(r.heading) * r.speed;
    r.x += r.vx * clampedDt;
    r.z += r.vz * clampedDt;
    r.wheelSpin += r.speed * clampedDt * 2.4;

    // Rival <-> Player physical racing rub/bump
    const pdx = player.x - r.x;
    const pdz = player.z - r.z;
    const minSep = 3.85;
    const distSq = pdx * pdx + pdz * pdz;
    if (distSq < minSep * minSep && distSq > 0.0001) {
      const pdist = Math.sqrt(distSq);
      const nx = pdx / pdist;
      const nz = pdz / pdist;
      const overlap = minSep - pdist;
      player.x += nx * overlap * 0.65;
      player.z += nz * overlap * 0.65;
      r.x -= nx * overlap * 0.35;
      r.z -= nz * overlap * 0.35;

      const relVx = player.vx - r.vx;
      const relVz = player.vz - r.vz;
      const vn = relVx * nx + relVz * nz;
      if (vn < 0) {
        playerCollisionImpact = Math.max(playerCollisionImpact, -vn);
        player.vx -= 0.9 * vn * nx;
        player.vz -= 0.9 * vn * nz;
        r.speed *= 0.88;
      }
    }
  }

  return { playerCollisionImpact };
}

export function computePlayerRacePosition(
  playerX: number,
  playerZ: number,
  playerCheckpointsCleared: number,
  rivals: readonly RivalRacer[],
): { position: number; totalRacers: number } {
  const playerFinished = playerCheckpointsCleared > CIRCUIT_CHECKPOINT_IDS.length;
  const playerTargetLm =
    playerCheckpointsCleared >= CIRCUIT_CHECKPOINT_IDS.length
      ? FINISH_LINE_LANDMARK
      : (NAIROBI_LANDMARKS.find((l) => l.id === CIRCUIT_CHECKPOINT_IDS[playerCheckpointsCleared]) ??
        NAIROBI_LANDMARKS[0]);
  const playerDist = Math.hypot(playerTargetLm.waypointX - playerX, playerTargetLm.waypointZ - playerZ);

  let aheadCount = 0;
  for (const r of rivals) {
    if (playerFinished) {
      if (r.finished) aheadCount++;
      continue;
    }
    if (r.finished) {
      aheadCount++;
      continue;
    }
    if (r.checkpointsCleared > playerCheckpointsCleared) {
      aheadCount++;
    } else if (r.checkpointsCleared === playerCheckpointsCleared) {
      const rivalTargetLm =
        r.checkpointsCleared >= CIRCUIT_CHECKPOINT_IDS.length
          ? FINISH_LINE_LANDMARK
          : (NAIROBI_LANDMARKS.find((l) => l.id === CIRCUIT_CHECKPOINT_IDS[r.checkpointsCleared]) ??
            NAIROBI_LANDMARKS[0]);
      const rivalDist = Math.hypot(rivalTargetLm.waypointX - r.x, rivalTargetLm.waypointZ - r.z);
      if (rivalDist < playerDist) {
        aheadCount++;
      }
    }
  }

  return {
    position: aheadCount + 1,
    totalRacers: rivals.length + 1,
  };
}

export function classifyRelativeDirection(bearingDeltaRad: number): RelativeDirection {
  const abs = Math.abs(bearingDeltaRad);
  if (abs <= 0.58) return 'AHEAD';
  if (abs >= 2.45) return 'BEHIND';
  return bearingDeltaRad > 0 ? 'RIGHT' : 'LEFT';
}

/**
 * Computes real-time direction identifiers showing where rival racers went
 * (relative bearing, turn side, distance, and current Nairobi street).
 */
export function computeRivalDirectionTrackers(
  playerX: number,
  playerZ: number,
  playerHeading: number,
  playerCheckpointsCleared: number,
  rivals: readonly RivalRacer[],
): RivalDirectionTracker[] {
  let leaderId = '';
  let bestRankScore = -Infinity;
  for (const r of rivals) {
    const score = r.finished ? 10000 - (r.finishTime ?? 0) : r.checkpointsCleared * 1000 + r.waypointIdx * 10;
    if (score > bestRankScore) {
      bestRankScore = score;
      leaderId = r.id;
    }
  }

  return rivals
    .map((r) => {
      const dx = r.x - playerX;
      const dz = r.z - playerZ;
      const distanceMeters = Math.round(Math.hypot(dx, dz));
      const worldBearing = Math.atan2(dx, -dz);
      const bearingDeltaRad = normalizeAngle(worldBearing - playerHeading);
      const directionLabel = classifyRelativeDirection(bearingDeltaRad);
      const streetName = getStreetNameAt(r.x, r.z);
      const shortName = r.name.split('·')[0].trim();
      const isAheadInRace =
        r.finished ||
        r.checkpointsCleared > playerCheckpointsCleared ||
        (r.checkpointsCleared === playerCheckpointsCleared && distanceMeters > 6);

      return {
        id: r.id,
        shortName,
        color: '#' + r.primaryColor.toString(16).padStart(6, '0'),
        distanceMeters,
        bearingDeltaRad,
        directionLabel,
        streetName,
        checkpointsCleared: r.checkpointsCleared,
        isAheadInRace,
        isLeader: r.id === leaderId,
      };
    })
    .sort((a, b) => {
      if (a.isLeader !== b.isLeader) return a.isLeader ? -1 : 1;
      if (a.isAheadInRace !== b.isAheadInRace) return a.isAheadInRace ? -1 : 1;
      return a.distanceMeters - b.distanceMeters;
    });
}

/**
 * Finds the exact next corner / waypoint along the active checkpoint leg
 * so drivers always receive unambiguous street-following turns without getting lost.
 */
export function getCircuitNextTurnHint(
  playerX: number,
  playerZ: number,
  playerHeading: number,
  playerCheckpointsCleared: number,
): CircuitTurnHint {
  const { startIdx, endIdx } = getActiveCircuitLegRange(playerCheckpointsCleared);

  // Locate closest waypoint along the active leg `[startIdx .. endIdx]`
  let closestIdx = endIdx;
  let closestDist = Infinity;
  for (let i = startIdx; i <= endIdx; i++) {
    const wp = CIRCUIT_RACING_WAYPOINTS[i];
    const d = Math.hypot(wp.x - playerX, wp.z - playerZ);
    if (d < closestDist) {
      closestDist = d;
      closestIdx = i;
    }
  }

  // Advance target index if player already reached/passed the closest intermediate corner
  let targetIdx = closestIdx;
  if (targetIdx < endIdx) {
    const curWp = CIRCUIT_RACING_WAYPOINTS[targetIdx];
    const nextWp = CIRCUIT_RACING_WAYPOINTS[targetIdx + 1];
    const toCur = Math.hypot(curWp.x - playerX, curWp.z - playerZ);
    const segDx = nextWp.x - curWp.x;
    const segDz = nextWp.z - curWp.z;
    const dotAlong = (playerX - curWp.x) * segDx + (playerZ - curWp.z) * segDz;
    if (toCur < 36 || dotAlong > 0) {
      targetIdx = Math.min(endIdx, targetIdx + 1);
    }
  }

  const bestWp = CIRCUIT_RACING_WAYPOINTS[targetIdx];
  const dx = bestWp.x - playerX;
  const dz = bestWp.z - playerZ;
  const distanceMeters = Math.round(Math.hypot(dx, dz));
  const targetBearing = Math.atan2(dx, -dz);
  const bearingDeltaRad = normalizeAngle(targetBearing - playerHeading);

  const isWrongWay = Math.abs(bearingDeltaRad) > 2.25;

  // If approaching an upcoming intermediate corner roughly facing forward, look one waypoint past it
  // to tell the player WHICH direction to turn at that junction!
  let previewDirection = classifyRelativeDirection(bearingDeltaRad);
  let streetLabel = bestWp.isFinishLine ? 'FINISH LINE · Uhuru Hwy' : getStreetNameAt(bestWp.x, bestWp.z);

  if (!isWrongWay && Math.abs(bearingDeltaRad) < 1.35 && !bestWp.isFinishLine && targetIdx < endIdx) {
    const afterWp = CIRCUIT_RACING_WAYPOINTS[targetIdx + 1];
    const incomingBearing = Math.atan2(bestWp.x - playerX, -(bestWp.z - playerZ));
    const outgoingBearing = Math.atan2(afterWp.x - bestWp.x, -(afterWp.z - bestWp.z));
    const cornerTurnRad = normalizeAngle(outgoingBearing - incomingBearing);
    if (distanceMeters < 85 && Math.abs(cornerTurnRad) > 0.52) {
      previewDirection = cornerTurnRad > 0 ? 'RIGHT' : 'LEFT';
      streetLabel = getStreetNameAt(afterWp.x, afterWp.z);
    }
  }

  // Check perpendicular distance from player to nearest segment of active leg for off-route alert
  let minPathDist = closestDist;
  if (startIdx === 0) {
    const firstWp = CIRCUIT_RACING_WAYPOINTS[0];
    const abx = firstWp.x - PLAYER_SPAWN.x;
    const abz = firstWp.z - PLAYER_SPAWN.z;
    const lenSq = abx * abx + abz * abz;
    if (lenSq > 0.01) {
      const t = Math.max(
        0,
        Math.min(1, ((playerX - PLAYER_SPAWN.x) * abx + (playerZ - PLAYER_SPAWN.z) * abz) / lenSq),
      );
      const px = PLAYER_SPAWN.x + abx * t;
      const pz = PLAYER_SPAWN.z + abz * t;
      minPathDist = Math.min(minPathDist, Math.hypot(playerX - px, playerZ - pz));
    }
  }
  for (let i = startIdx; i < endIdx; i++) {
    const a = CIRCUIT_RACING_WAYPOINTS[i];
    const b = CIRCUIT_RACING_WAYPOINTS[i + 1];
    const abx = b.x - a.x;
    const abz = b.z - a.z;
    const lenSq = abx * abx + abz * abz;
    if (lenSq > 0.01) {
      const t = Math.max(0, Math.min(1, ((playerX - a.x) * abx + (playerZ - a.z) * abz) / lenSq));
      const px = a.x + abx * t;
      const pz = a.z + abz * t;
      minPathDist = Math.min(minPathDist, Math.hypot(playerX - px, playerZ - pz));
    }
  }

  return {
    direction: previewDirection,
    streetName: streetLabel,
    distanceMeters,
    bearingDeltaRad,
    isWrongWay: Math.abs(bearingDeltaRad) > 2.25,
    isOffRoute: minPathDist > 75,
    targetPoint: { x: bestWp.x, z: bestWp.z },
  };
}

