import { NAIROBI_ROUNDABOUTS, NAIROBI_STREETS, type StreetSegment } from './nairobiMap';
import type { PedestrianAgent } from './pedestrians';
import type { PlayerVehicleState } from './physics';
import type { RivalRacer } from './rivals';

export type TrafficArchetype = 'matatu' | 'bodaboda' | 'cityhoppa' | 'saloon' | 'safari';

export type TurnSignal = 'none' | 'left' | 'right';

export interface ActiveVehicleTurn {
  targetStreetId: string;
  targetAxis: 'ns' | 'ew';
  targetDir: 1 | -1;
  targetLaneCoord: number;
  junctionCoord: number;
  p0x: number;
  p0z: number;
  pcx: number;
  pcz: number;
  p1x: number;
  p1z: number;
  t: number; // 0..1 curve parameter
  arcLength: number;
  signal: TurnSignal;
  roundabout?: {
    cx: number;
    cz: number;
    theta0: number;
    sweep: number;
    r0: number;
    rMid: number;
    r1: number;
  };
}

export interface PlannedJunctionTurn {
  junctionCoord: number;
  targetStreet: StreetSegment;
  targetDir: 1 | -1;
  targetLaneCoord: number;
  signal: TurnSignal;
}

export interface TrafficAgent {
  id: string;
  archetype: TrafficArchetype;
  streetId: string;
  axis: 'ns' | 'ew';
  /** +1 moves toward positive coord (+Z or +X); -1 moves toward negative coord (-Z or -X) */
  dir: 1 | -1;
  laneSlot: 0 | 1;
  laneCoord: number; // Base axis coordinate in left-hand Kenyan lane
  laneOffset: number; // Dynamic lateral weave / stage pull-over / roundabout skirting offset (meters)
  progress: number; // Current coordinate along street axis
  minBound: number;
  maxBound: number;
  x: number;
  z: number;
  heading: number;
  baseSpeed: number;
  currentSpeed: number;
  length: number;
  radius: number;
  routeNumber?: string;
  liveryIndex: number;
  stopTimer: number;
  stageCooldown: number;
  braking: boolean;
  turnSignal: TurnSignal;
  decisionSeed: number;
  turnsCompleted: number;
  plannedTurn: PlannedJunctionTurn | null;
  activeTurn: ActiveVehicleTurn | null;
  lastJunctionCoord: number | null;
}

export interface ForwardObstacleAlert {
  agentId: string;
  archetype: TrafficArchetype;
  label: string;
  distanceMeters: number;
  ttcSeconds: number;
  avoidSide: 'LEFT' | 'RIGHT';
  severity: 'warning' | 'critical';
}

export interface SignalPhase {
  /** 'ns-green' | 'ns-amber' | 'ew-green' | 'ew-amber' */
  state: 'ns-green' | 'ns-amber' | 'ew-green' | 'ew-amber';
  timer: number;
}

export interface RoadIntersection {
  id: string;
  nsStreet: StreetSegment;
  ewStreet: StreetSegment;
  x: number;
  z: number;
}

export const NAIROBI_INTERSECTIONS: RoadIntersection[] = (() => {
  const nsStreets = NAIROBI_STREETS.filter((s) => s.axis === 'ns');
  const ewStreets = NAIROBI_STREETS.filter((s) => s.axis === 'ew');
  const list: RoadIntersection[] = [];
  for (const ns of nsStreets) {
    for (const ew of ewStreets) {
      if (
        ew.coord >= ns.start + 16 &&
        ew.coord <= ns.end - 16 &&
        ns.coord >= ew.start + 16 &&
        ns.coord <= ew.end - 16
      ) {
        list.push({
          id: `ix-${ns.id}-${ew.id}`,
          nsStreet: ns,
          ewStreet: ew,
          x: ns.coord,
          z: ew.coord,
        });
      }
    }
  }
  return list;
})();

const STREET_BY_ID = new Map<string, StreetSegment>(NAIROBI_STREETS.map((s) => [s.id, s]));

export function createSignalPhase(): SignalPhase {
  return { state: 'ns-green', timer: 0 };
}

export function stepSignalPhase(signal: SignalPhase, dt: number): SignalPhase {
  const cycle = 16; // 6s NS green, 2s NS amber, 6s EW green, 2s EW amber
  signal.timer = (signal.timer + dt) % cycle;
  if (signal.timer < 6) signal.state = 'ns-green';
  else if (signal.timer < 8) signal.state = 'ns-amber';
  else if (signal.timer < 14) signal.state = 'ew-green';
  else signal.state = 'ew-amber';
  return signal;
}

/**
 * Computes the Kenyan LEFT-HAND lane coordinate for a street & travel direction.
 * Heading:
 *  - NS dir = -1 (North, -Z): left is -X => coord - offset
 *  - NS dir = +1 (South, +Z): left is +X => coord + offset
 *  - EW dir = +1 (East, +X):  left is -Z => coord - offset
 *  - EW dir = -1 (West, -X):  left is +Z => coord + offset
 */
export function getLeftHandLaneCoord(
  axis: 'ns' | 'ew',
  streetCoord: number,
  dir: 1 | -1,
  streetWidth: number,
  laneOffsetIndex: 0 | 1 = 0,
): number {
  const baseOffset = Math.max(3.6, streetWidth * 0.24) + laneOffsetIndex * 2.5;
  if (axis === 'ns') {
    return dir === -1 ? streetCoord - baseOffset : streetCoord + baseOffset;
  }
  return dir === 1 ? streetCoord - baseOffset : streetCoord + baseOffset;
}

export function getHeadingForAxisDir(axis: 'ns' | 'ew', dir: 1 | -1): number {
  if (axis === 'ns') {
    return dir === -1 ? 0 : Math.PI;
  }
  return dir === 1 ? Math.PI / 2 : -Math.PI / 2;
}

function getAxisDirUnitVec(axis: 'ns' | 'ew', dir: 1 | -1): { x: number; z: number } {
  return axis === 'ns' ? { x: 0, z: dir } : { x: dir, z: 0 };
}

function classifyTurnSignal(
  oldAxis: 'ns' | 'ew',
  oldDir: 1 | -1,
  newAxis: 'ns' | 'ew',
  newDir: 1 | -1,
): TurnSignal {
  const a = getAxisDirUnitVec(oldAxis, oldDir);
  const b = getAxisDirUnitVec(newAxis, newDir);
  const crossY = a.x * b.z - a.z * b.x;
  if (crossY < -0.5) return 'left';
  if (crossY > 0.5) return 'right';
  return 'none';
}

const MATATU_ROUTES = ['111', '46', '237', '125', '33', '100', '44'];

/**
 * Deterministically populates Nairobi CBD streets with autonomous Kenyan road vehicles:
 * Matatus, Boda-Bodas, City Hoppa buses, Saloon taxis, and Safari Land Cruisers.
 */
export function createTrafficFleet(): TrafficAgent[] {
  const agents: TrafficAgent[] = [];
  const archetypes: TrafficArchetype[] = [
    'matatu',
    'saloon',
    'matatu',
    'bodaboda',
    'matatu',
    'cityhoppa',
    'matatu',
    'safari',
    'bodaboda',
    'saloon',
  ];

  let idx = 0;
  for (const street of NAIROBI_STREETS) {
    const span = street.end - street.start;
    const countPerDir = street.width >= 24 ? 3 : 2;

    for (const dir of [1, -1] as const) {
      for (let k = 0; k < countPerDir; k++) {
        const archetype = archetypes[idx % archetypes.length];
        const laneSlot: 0 | 1 = archetype === 'bodaboda' ? 1 : 0;
        const laneCoord = getLeftHandLaneCoord(street.axis, street.coord, dir, street.width, laneSlot);
        const frac = (k + 0.35 + (idx % 3) * 0.12) / countPerDir;
        let progress = street.start + 18 + (span - 36) * Math.min(0.95, frac);

        // Keep initial Kenyatta Avenue launch corridor (-285..-172) clear at t=0
        if (street.id === 'kenyatta-ave' && progress < -172) {
          progress = -96 + k * 64;
        }

        const baseSpeed =
          archetype === 'bodaboda'
            ? 19 + (idx % 4)
            : archetype === 'matatu'
              ? 18 + (idx % 3) * 1.8
              : archetype === 'cityhoppa'
                ? 12.5
                : archetype === 'safari'
                  ? 15
                  : 15.5 + (idx % 3);

        const length =
          archetype === 'cityhoppa'
            ? 8.4
            : archetype === 'matatu'
              ? 5.2
              : archetype === 'bodaboda'
                ? 2.1
                : 4.4;

        const radius =
          archetype === 'cityhoppa'
            ? 2.4
            : archetype === 'bodaboda'
              ? 1.0
              : 1.9;

        const initialSkirt = computeRoundaboutSkirtOffset(street.axis, progress, laneCoord);
        const x = street.axis === 'ns' ? laneCoord + initialSkirt : progress;
        const z = street.axis === 'ns' ? progress : laneCoord + initialSkirt;

        agents.push({
          id: `tf-${street.id}-${dir === 1 ? 'p' : 'n'}-${k}`,
          archetype,
          streetId: street.id,
          axis: street.axis,
          dir,
          laneSlot,
          laneCoord,
          laneOffset: 0,
          progress,
          minBound: street.start + 6,
          maxBound: street.end - 6,
          x,
          z,
          heading: getHeadingForAxisDir(street.axis, dir),
          baseSpeed,
          currentSpeed: baseSpeed * 0.7,
          length,
          radius,
          routeNumber: archetype === 'matatu' ? MATATU_ROUTES[idx % MATATU_ROUTES.length] : undefined,
          liveryIndex: idx % 4,
          stopTimer: 0,
          stageCooldown: 6 + (idx % 5) * 2.5,
          braking: false,
          turnSignal: 'none',
          decisionSeed: idx * 7 + 3,
          turnsCompleted: 0,
          plannedTurn: null,
          activeTurn: null,
          lastJunctionCoord: null,
        });
        idx++;
      }
    }
  }

  return agents;
}

const MAJOR_NS_COORDS = NAIROBI_STREETS.filter((s) => s.axis === 'ns').map((s) => s.coord);
const MAJOR_EW_COORDS = NAIROBI_STREETS.filter((s) => s.axis === 'ew').map((s) => s.coord);

const TURN_ENTRY_RADIUS = 16.5;

function chooseAutonomousTurn(a: TrafficAgent, street: StreetSegment): PlannedJunctionTurn | null {
  // Find nearest upcoming intersection along agent travel direction
  let nearestIx: RoadIntersection | null = null;
  let nearestDist = Infinity;

  for (const ix of NAIROBI_INTERSECTIONS) {
    const matches = a.axis === 'ns' ? ix.nsStreet.id === street.id : ix.ewStreet.id === street.id;
    if (!matches) continue;
    const jCoord = a.axis === 'ns' ? ix.z : ix.x;
    if (a.lastJunctionCoord !== null && Math.abs(jCoord - a.lastJunctionCoord) < 8) {
      continue;
    }
    const dist = (jCoord - a.progress) * a.dir;
    if (dist > 14.8 && dist < 34 && dist < nearestDist) {
      nearestDist = dist;
      nearestIx = ix;
    }
  }

  if (!nearestIx) return null;

  const targetStreet = a.axis === 'ns' ? nearestIx.ewStreet : nearestIx.nsStreet;
  const crossCoord = a.axis === 'ns' ? nearestIx.x : nearestIx.z;
  const jCoord = a.axis === 'ns' ? nearestIx.z : nearestIx.x;

  // Determine valid exit directions (+1 or -1) on the crossing street that stay clear of dead ends
  const validDirs: (1 | -1)[] = [];
  if (crossCoord + 28 < targetStreet.end) validDirs.push(1);
  if (crossCoord - 28 > targetStreet.start) validDirs.push(-1);
  if (validDirs.length === 0) return null;

  // Deterministic pseudo-random selector based on vehicle seed + turn history
  const hash = Math.abs((a.decisionSeed * 31 + a.turnsCompleted * 17 + Math.round(Math.abs(jCoord))) % 10);

  // Buses tend to stay straight more often; saloons/safaris/matatus turn more frequently (~50%)
  const straightBias = a.archetype === 'cityhoppa' ? 6 : 4;
  if (hash < straightBias) {
    // Only go straight if current street continues beyond junction; otherwise force a turn!
    const aheadRemaining = a.dir === 1 ? a.maxBound - jCoord : jCoord - a.minBound;
    if (aheadRemaining > 26) {
      return null;
    }
  }

  const chosenDir = validDirs[hash % validDirs.length];
  const slot: 0 | 1 = a.laneSlot ?? (a.archetype === 'bodaboda' ? 1 : 0);
  const targetLaneCoord = getLeftHandLaneCoord(
    targetStreet.axis,
    targetStreet.coord,
    chosenDir,
    targetStreet.width,
    slot,
  );
  const signal = classifyTurnSignal(a.axis, a.dir, targetStreet.axis, chosenDir);

  return {
    junctionCoord: jCoord,
    targetStreet,
    targetDir: chosenDir,
    targetLaneCoord,
    signal,
  };
}

function beginIntersectionTurn(a: TrafficAgent, plan: PlannedJunctionTurn, currentStreet: StreetSegment): void {
  const jCoord = plan.junctionCoord;
  const crossCoord = currentStreet.coord;
  const ixX = a.axis === 'ns' ? currentStreet.coord : jCoord;
  const ixZ = a.axis === 'ns' ? jCoord : currentStreet.coord;
  const rb = NAIROBI_ROUNDABOUTS.find(
    (r) => Math.hypot(r.x - ixX, r.z - ixZ) <= r.outerRadius + 4,
  );
  const entryDist = rb ? Math.max(TURN_ENTRY_RADIUS, rb.outerRadius - 1.5) : TURN_ENTRY_RADIUS;

  const p0x = a.x;
  const p0z = a.z;

  const p1x =
    plan.targetStreet.axis === 'ns'
      ? plan.targetLaneCoord
      : crossCoord + plan.targetDir * entryDist;
  const p1z =
    plan.targetStreet.axis === 'ns'
      ? crossCoord + plan.targetDir * entryDist
      : plan.targetLaneCoord;

  const pcx = plan.targetStreet.axis === 'ns' ? plan.targetLaneCoord : a.laneCoord;
  const pcz = plan.targetStreet.axis === 'ns' ? a.laneCoord : plan.targetLaneCoord;

  if (rb) {
    const r0 = Math.hypot(p0x - rb.x, p0z - rb.z);
    const r1 = Math.hypot(p1x - rb.x, p1z - rb.z);
    const rMid = Math.max(rb.islandRadius + 4.4, (r0 + r1) * 0.5);
    const theta0 = Math.atan2(p0z - rb.z, p0x - rb.x);
    const theta1 = Math.atan2(p1z - rb.z, p1x - rb.x);
    let sweep = theta1 - theta0;
    // Left turns sweep smoothly (~90 deg); right turns circulate clockwise (~225-270 deg)
    if (plan.signal === 'left') {
      while (sweep > 0) sweep -= Math.PI * 2;
      while (sweep < -Math.PI) sweep += Math.PI * 2;
    } else {
      while (sweep <= 0.25) sweep += Math.PI * 2;
    }
    const arcLength = Math.max(14, Math.abs(sweep) * rMid);
    a.activeTurn = {
      targetStreetId: plan.targetStreet.id,
      targetAxis: plan.targetStreet.axis,
      targetDir: plan.targetDir,
      targetLaneCoord: plan.targetLaneCoord,
      junctionCoord: jCoord,
      p0x,
      p0z,
      pcx,
      pcz,
      p1x,
      p1z,
      t: 0,
      arcLength,
      signal: plan.signal,
      roundabout: {
        cx: rb.x,
        cz: rb.z,
        theta0,
        sweep,
        r0,
        rMid,
        r1,
      },
    };
  } else {
    const chord = Math.hypot(p1x - p0x, p1z - p0z);
    const arcLength = Math.max(12, chord * 1.18);
    a.activeTurn = {
      targetStreetId: plan.targetStreet.id,
      targetAxis: plan.targetStreet.axis,
      targetDir: plan.targetDir,
      targetLaneCoord: plan.targetLaneCoord,
      junctionCoord: jCoord,
      p0x,
      p0z,
      pcx,
      pcz,
      p1x,
      p1z,
      t: 0,
      arcLength,
      signal: plan.signal,
    };
  }
  a.turnSignal = plan.signal;
  a.plannedTurn = null;
}

function beginDeadEndUTurn(a: TrafficAgent, street: StreetSegment): void {
  const newDir: 1 | -1 = a.dir === 1 ? -1 : 1;
  const slot: 0 | 1 = a.laneSlot ?? (a.archetype === 'bodaboda' ? 1 : 0);
  const newLaneCoord = getLeftHandLaneCoord(street.axis, street.coord, newDir, street.width, slot);
  const clampedProg = Math.max(street.start + 10, Math.min(street.end - 10, a.progress));

  const p0x = a.x;
  const p0z = a.z;
  const p1x = a.axis === 'ns' ? newLaneCoord : clampedProg - newDir * 2;
  const p1z = a.axis === 'ns' ? clampedProg - newDir * 2 : newLaneCoord;
  const pcx = a.axis === 'ns' ? street.coord : clampedProg + a.dir * 8;
  const pcz = a.axis === 'ns' ? clampedProg + a.dir * 8 : street.coord;

  a.activeTurn = {
    targetStreetId: street.id,
    targetAxis: a.axis,
    targetDir: newDir,
    targetLaneCoord: newLaneCoord,
    junctionCoord: clampedProg,
    p0x,
    p0z,
    pcx,
    pcz,
    p1x,
    p1z,
    t: 0,
    arcLength: Math.max(14, Math.hypot(p1x - p0x, p1z - p0z) * 1.55),
    signal: 'right',
  };
  a.turnSignal = 'right';
  a.plannedTurn = null;
}

function computeRoundaboutSkirtOffset(
  axis: 'ns' | 'ew',
  progress: number,
  laneCoord: number,
): number {
  let offset = 0;
  for (const rb of NAIROBI_ROUNDABOUTS) {
    const rbProg = axis === 'ns' ? rb.z : rb.x;
    const rbLat = axis === 'ns' ? rb.x : rb.z;
    const latGap = laneCoord - rbLat;
    if (Math.abs(latGap) >= rb.islandRadius + 2.4) continue;

    const alongDist = Math.abs(progress - rbProg);
    const skirtZone = rb.outerRadius + 5;
    if (alongDist < skirtZone) {
      const bell = Math.cos((alongDist / skirtZone) * (Math.PI / 2));
      const neededOut = rb.islandRadius + 2.6 - Math.abs(latGap);
      const sign = latGap >= 0 ? 1 : -1;
      offset += sign * neededOut * bell * bell;
    }
  }
  return offset;
}

export function stepTrafficFleet(
  agents: TrafficAgent[],
  signal: SignalPhase,
  player: PlayerVehicleState,
  dt: number,
  pedestrians?: readonly PedestrianAgent[],
  rivals?: readonly RivalRacer[],
): { playerCollisionImpact: number } {
  const clampedDt = Math.min(Math.max(dt, 0), 0.05);
  let playerCollisionImpact = 0;

  for (let i = 0; i < agents.length; i++) {
    const a = agents[i];
    const currentStreet = STREET_BY_ID.get(a.streetId);
    let targetSpeed = a.baseSpeed;
    let desiredLaneOffset = 0;
    a.braking = false;

    const fwdX = Math.sin(a.heading);
    const fwdZ = -Math.cos(a.heading);

    // 1. Traffic signal obedience at major CBD intersections (when cruising toward junction)
    const isGreen = a.axis === 'ns' ? signal.state === 'ns-green' : signal.state === 'ew-green';
    if (!a.activeTurn && !isGreen) {
      const junctionCoords = a.axis === 'ns' ? MAJOR_EW_COORDS : MAJOR_NS_COORDS;
      for (const jc of junctionCoords) {
        const distAhead = (jc - a.progress) * a.dir;
        // Stop just before zebra crossing (14m to 27m ahead of junction center)
        if (distAhead > 14.5 && distAhead < 27) {
          targetSpeed = 0;
          a.braking = true;
          break;
        }
      }
    }

    // 2. Matatu stage pickup stops & lane-weave overtaking behavior
    if (!a.activeTurn && a.archetype === 'matatu') {
      if (a.stopTimer > 0) {
        a.stopTimer = Math.max(0, a.stopTimer - clampedDt);
        targetSpeed = 0;
        desiredLaneOffset = a.dir * -1.45; // Pull toward outer stage curb
        a.braking = true;
      } else {
        a.stageCooldown = Math.max(0, a.stageCooldown - clampedDt);
        const nearStageCorridor =
          (a.streetId === 'moi' ||
            a.streetId === 'moi-ave' ||
            a.streetId === 'tom-mboya' ||
            a.streetId === 'kenyatta' ||
            a.streetId === 'kenyatta-ave') &&
          Math.abs(a.progress % 95) < 5;
        if (a.stageCooldown <= 0 && nearStageCorridor && isGreen && !a.plannedTurn) {
          a.stopTimer = 1.6;
          a.stageCooldown = 14 + (a.liveryIndex % 3) * 3;
          targetSpeed = 0;
          a.braking = true;
        }
      }
    }

    // 3. Autonomous intersection lookahead & corner turning commitment
    if (!a.activeTurn && currentStreet) {
      if (!a.plannedTurn && (a.turnSignal === 'none' || a.turnSignal === undefined)) {
        const plan = chooseAutonomousTurn(a, currentStreet);
        if (plan) {
          a.plannedTurn = plan;
          a.turnSignal = plan.signal;
        }
      }

      if (a.plannedTurn) {
        const distToJunction = (a.plannedTurn.junctionCoord - a.progress) * a.dir;
        const ixX = a.axis === 'ns' ? a.laneCoord : a.plannedTurn.junctionCoord;
        const ixZ = a.axis === 'ns' ? a.plannedTurn.junctionCoord : a.laneCoord;
        const nearRb = NAIROBI_ROUNDABOUTS.find(
          (r) => Math.hypot(r.x - ixX, r.z - ixZ) <= r.outerRadius + 6,
        );
        const triggerRadius = nearRb ? Math.max(TURN_ENTRY_RADIUS, nearRb.outerRadius - 1.5) : TURN_ENTRY_RADIUS;
        if (distToJunction <= triggerRadius && distToJunction >= 2) {
          beginIntersectionTurn(a, a.plannedTurn, currentStreet);
        } else if (distToJunction < 0) {
          // Passed without triggering (e.g., high speed tick), reset cleanly
          a.plannedTurn = null;
          a.turnSignal = 'none';
        } else if (distToJunction < triggerRadius + 12) {
          // Cornering deceleration prior to intersection turn
          targetSpeed = Math.min(targetSpeed, Math.min(12.5, a.baseSpeed * 0.65));
        }
      } else {
        // Trigger smooth U-turn instead of teleporting at street ends
        const remainingToEnd = a.dir === 1 ? a.maxBound - a.progress : a.progress - a.minBound;
        if (remainingToEnd <= 5.5) {
          beginDeadEndUTurn(a, currentStreet);
        }
      }
    }

    if (a.activeTurn) {
      targetSpeed = Math.min(targetSpeed, Math.min(12.0, a.baseSpeed * 0.65));
      a.turnSignal = a.activeTurn.signal;
    }

    // 4. Forward collision avoidance: same-lane traffic + intersecting cross-traffic
    for (let j = 0; j < agents.length; j++) {
      if (i === j) continue;
      const b = agents[j];

      // Same street & direction fast check + matatu overtake
      if (
        !a.activeTurn &&
        !b.activeTurn &&
        b.streetId === a.streetId &&
        b.dir === a.dir &&
        Math.abs(b.laneCoord + b.laneOffset - (a.laneCoord + a.laneOffset)) < 2.3
      ) {
        const gap = (b.progress - a.progress) * a.dir;
        const safeGap = (a.length + b.length) * 0.5 + 7.5;
        if (gap > 0 && gap < safeGap) {
          if (
            a.archetype === 'matatu' &&
            a.stopTimer <= 0 &&
            !a.plannedTurn &&
            b.currentSpeed < a.baseSpeed - 1.5
          ) {
            // Matatu weaves into adjacent inner lane to overtake slower traffic
            desiredLaneOffset = a.dir * 2.25;
            targetSpeed = Math.max(targetSpeed * 0.92, b.currentSpeed + 3.5);
          } else {
            targetSpeed = Math.min(targetSpeed, Math.max(0, b.currentSpeed * 0.72));
            a.braking = true;
          }
          continue;
        }
      }

      // Spatial forward corridor check for intersecting/turning cross-traffic
      const dxB = b.x - a.x;
      const dzB = b.z - a.z;
      const distBSq = dxB * dxB + dzB * dzB;
      if (distBSq < 19 * 19) {
        const aheadDot = dxB * fwdX + dzB * fwdZ;
        const sideDot = Math.abs(dxB * -fwdZ + dzB * fwdX);
        const minGap = (a.length + b.length) * 0.5 + 4.8;
        if (aheadDot > 0.5 && aheadDot < minGap && sideDot < a.radius + b.radius + 0.9) {
          targetSpeed = Math.min(targetSpeed, aheadDot < minGap * 0.68 ? 0 : b.currentSpeed * 0.6);
          a.braking = true;
        }
      }
    }

    // 5. Slow down for AI rival racers directly in front
    if (rivals) {
      for (const r of rivals) {
        const dxR = r.x - a.x;
        const dzR = r.z - a.z;
        if (dxR * dxR + dzR * dzR < 17 * 17) {
          const aheadDot = dxR * fwdX + dzR * fwdZ;
          const sideDot = Math.abs(dxR * -fwdZ + dzR * fwdX);
          if (aheadDot > 0 && aheadDot < 13.5 && sideDot < 3.0) {
            targetSpeed = Math.min(targetSpeed, 2);
            a.braking = true;
          }
        }
      }
    }

    // 6. Yield smoothly if a pedestrian steps close to the vehicle's forward corridor
    if (pedestrians) {
      for (const ped of pedestrians) {
        const dxPed = ped.x - a.x;
        const dzPed = ped.z - a.z;
        if (dxPed * dxPed + dzPed * dzPed < 14 * 14) {
          const aheadDot = dxPed * fwdX + dzPed * fwdZ;
          const sideDot = Math.abs(dxPed * -fwdZ + dzPed * fwdX);
          if (aheadDot > 0.5 && aheadDot < 11.5 && sideDot < a.radius + 1.1) {
            targetSpeed = 0;
            a.braking = true;
            break;
          }
        }
      }
    }

    // 7. Slow down if player is directly in front
    const dxP = player.x - a.x;
    const dzP = player.z - a.z;
    const distPSq = dxP * dxP + dzP * dzP;
    if (distPSq < 18 * 18) {
      const aheadDot = dxP * fwdX + dzP * fwdZ;
      const sideDot = Math.abs(dxP * -fwdZ + dzP * fwdX);
      if (aheadDot > 0 && aheadDot < 15 && sideDot < 3.2) {
        targetSpeed = 0;
        a.braking = true;
      }
    }

    const rate = targetSpeed < a.currentSpeed ? 14 : 7;
    a.currentSpeed += (targetSpeed - a.currentSpeed) * Math.min(1, rate * clampedDt);

    // 8. Advance position either along smooth corner Bezier curve OR straight lane
    if (a.activeTurn) {
      const turn = a.activeTurn;
      turn.t += (a.currentSpeed * clampedDt) / turn.arcLength;
      if (turn.t >= 1) {
        // Complete turn onto destination street
        const destStreet = STREET_BY_ID.get(turn.targetStreetId);
        a.streetId = turn.targetStreetId;
        a.axis = turn.targetAxis;
        a.dir = turn.targetDir;
        a.laneCoord = turn.targetLaneCoord;
        a.laneOffset = 0;
        a.minBound = destStreet ? destStreet.start + 6 : -360;
        a.maxBound = destStreet ? destStreet.end - 6 : 360;
        a.progress = turn.targetAxis === 'ns' ? turn.p1z : turn.p1x;
        a.x = turn.p1x;
        a.z = turn.p1z;
        a.heading = getHeadingForAxisDir(turn.targetAxis, turn.targetDir);
        a.lastJunctionCoord = turn.junctionCoord;
        a.turnsCompleted = (a.turnsCompleted || 0) + 1;
        a.turnSignal = 'none';
        a.activeTurn = null;
      } else if (turn.roundabout) {
        const { cx, cz, theta0, sweep, r0, rMid, r1 } = turn.roundabout;
        const u = 1 - turn.t;
        const t = turn.t;
        const r = u * u * r0 + 2 * u * t * rMid + t * t * r1;
        const dr = 2 * u * (rMid - r0) + 2 * t * (r1 - rMid);
        const theta = theta0 + sweep * t;
        const cosT = Math.cos(theta);
        const sinT = Math.sin(theta);
        a.x = cx + r * cosT;
        a.z = cz + r * sinT;
        const tx = dr * cosT - r * sweep * sinT;
        const tz = dr * sinT + r * sweep * cosT;
        if (tx * tx + tz * tz > 0.0001) {
          a.heading = Math.atan2(tx, -tz);
        }
        a.progress = turn.targetAxis === 'ns' ? a.z : a.x;
      } else {
        const u = 1 - turn.t;
        const t = turn.t;
        a.x = u * u * turn.p0x + 2 * u * t * turn.pcx + t * t * turn.p1x;
        a.z = u * u * turn.p0z + 2 * u * t * turn.pcz + t * t * turn.p1z;
        const tx = 2 * u * (turn.pcx - turn.p0x) + 2 * t * (turn.p1x - turn.pcx);
        const tz = 2 * u * (turn.pcz - turn.p0z) + 2 * t * (turn.p1z - turn.pcz);
        if (tx * tx + tz * tz > 0.0001) {
          a.heading = Math.atan2(tx, -tz);
        }
        a.progress = turn.targetAxis === 'ns' ? a.z : a.x;
      }
    } else {
      a.progress += a.dir * a.currentSpeed * clampedDt;

      // Fallback clamp/wrap only for synthetic test agents lacking a NAIROBI_STREETS entry
      if (!currentStreet) {
        if (a.dir === 1 && a.progress > a.maxBound) {
          a.progress = a.minBound;
        } else if (a.dir === -1 && a.progress < a.minBound) {
          a.progress = a.maxBound;
        }
      }

      // Smooth lateral weave transition + roundabout island skirting
      const skirtOffset = computeRoundaboutSkirtOffset(a.axis, a.progress, a.laneCoord);
      a.laneOffset += (desiredLaneOffset - a.laneOffset) * Math.min(1, 3.6 * clampedDt);

      let lateralOffset = a.laneOffset + skirtOffset;
      if (a.archetype === 'bodaboda') {
        lateralOffset += Math.sin(a.progress * 0.08 + a.liveryIndex) * 0.8;
      }

      if (a.axis === 'ns') {
        a.x = a.laneCoord + lateralOffset;
        a.z = a.progress;
      } else {
        a.x = a.progress;
        a.z = a.laneCoord + lateralOffset;
      }
      a.heading = getHeadingForAxisDir(a.axis, a.dir);
    }

    // 9. Player <-> Traffic collision resolution
    const cdx = player.x - a.x;
    const cdz = player.z - a.z;
    const minSep = a.radius + 1.95;
    const cDistSq = cdx * cdx + cdz * cdz;
    if (cDistSq < minSep * minSep && cDistSq > 0.0001) {
      const dist = Math.sqrt(cDistSq);
      const nx = cdx / dist;
      const nz = cdz / dist;
      const overlap = minSep - dist;
      player.x += nx * overlap;
      player.z += nz * overlap;

      const relVx = player.vx - Math.sin(a.heading) * a.currentSpeed;
      const relVz = player.vz - -Math.cos(a.heading) * a.currentSpeed;
      const vn = relVx * nx + relVz * nz;
      if (vn < 0) {
        playerCollisionImpact = Math.max(playerCollisionImpact, -vn);
        player.vx -= 1.15 * vn * nx;
        player.vz -= 1.15 * vn * nz;
        player.vx *= 0.85;
        player.vz *= 0.85;
        a.currentSpeed *= 0.35;
      }
    }
  }

  return { playerCollisionImpact };
}

function formatTrafficLabel(agent: TrafficAgent): string {
  if (agent.archetype === 'matatu') {
    return agent.routeNumber ? `MATATU ${agent.routeNumber}` : 'MATATU';
  }
  if (agent.archetype === 'cityhoppa') return 'CITY HOPPA';
  if (agent.archetype === 'bodaboda') return 'BODA BODA';
  if (agent.archetype === 'safari') return 'SAFARI 4X4';
  return 'TAXI';
}

/**
 * Scans forward road path ahead of the player vehicle to detect encroaching Matatus
 * and CBD traffic, recommending the cleanest lateral dodge corridor (`LEFT` | `RIGHT`).
 */
export function detectForwardObstacle(
  player: Pick<PlayerVehicleState, 'x' | 'z' | 'heading' | 'speed' | 'vx' | 'vz'>,
  agents: readonly TrafficAgent[],
): ForwardObstacleAlert | null {
  if (player.speed < 7) return null;

  const fwdX = Math.sin(player.heading);
  const fwdZ = -Math.cos(player.heading);
  const rightX = Math.cos(player.heading);
  const rightZ = Math.sin(player.heading);

  let bestAlert: ForwardObstacleAlert | null = null;
  let bestTtc = Infinity;

  for (const a of agents) {
    const dx = a.x - player.x;
    const dz = a.z - player.z;
    const ahead = dx * fwdX + dz * fwdZ;
    if (ahead < 3.5 || ahead > 44) continue;

    const side = dx * rightX + dz * rightZ;
    const corridorHalfWidth = a.radius + 2.05;
    if (Math.abs(side) > corridorHalfWidth) continue;

    const agentVx = Math.sin(a.heading) * a.currentSpeed;
    const agentVz = -Math.cos(a.heading) * a.currentSpeed;
    const relFwdSpeed = (player.vx - agentVx) * fwdX + (player.vz - agentVz) * fwdZ;
    if (relFwdSpeed <= 2.5) continue;

    const netGap = Math.max(0.5, ahead - a.radius - 1.9);
    const ttcSeconds = netGap / relFwdSpeed;
    if (ttcSeconds > 2.35) continue;

    if (ttcSeconds < bestTtc) {
      bestTtc = ttcSeconds;
      const avoidSide: 'LEFT' | 'RIGHT' = side >= 0 ? 'LEFT' : 'RIGHT';
      bestAlert = {
        agentId: a.id,
        archetype: a.archetype,
        label: formatTrafficLabel(a),
        distanceMeters: Math.round(ahead),
        ttcSeconds: Number(ttcSeconds.toFixed(2)),
        avoidSide,
        severity: ttcSeconds < 1.25 || ahead < 18 ? 'critical' : 'warning',
      };
    }
  }

  return bestAlert;
}

/**
 * Computes smooth evasive lateral steering angle and speed factor for AI vehicles
 * navigating around matatus and CBD traffic obstacles.
 */
export function computeObstacleAvoidanceSteer(
  x: number,
  z: number,
  heading: number,
  speed: number,
  agents: readonly TrafficAgent[],
): { steerOffsetRad: number; speedScale: number } {
  const fwdX = Math.sin(heading);
  const fwdZ = -Math.cos(heading);
  const rightX = Math.cos(heading);
  const rightZ = Math.sin(heading);

  let steerOffsetRad = 0;
  let speedScale = 1.0;

  for (const a of agents) {
    const dx = a.x - x;
    const dz = a.z - z;
    const ahead = dx * fwdX + dz * fwdZ;
    if (ahead < 1.5 || ahead > 28) continue;

    const side = dx * rightX + dz * rightZ;
    const safeLateral = a.radius + 2.6;
    if (Math.abs(side) >= safeLateral) continue;

    const urgency = 1 - ahead / 28;
    const dodgeSign = side >= 0 ? -1 : 1;
    steerOffsetRad += dodgeSign * (0.42 + urgency * 0.55);

    if (ahead < 12 && Math.abs(side) < a.radius + 1.4 && speed > a.currentSpeed + 4) {
      speedScale = Math.min(speedScale, 0.72);
    }
  }

  steerOffsetRad = Math.max(-0.85, Math.min(0.85, steerOffsetRad));
  return { steerOffsetRad, speedScale };
}
