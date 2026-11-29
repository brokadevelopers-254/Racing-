import { ALL_OBSTACLE_COLLIDERS } from './nairobiMap';
import type { PlayerVehicleState } from './physics';

export interface SidewalkCorridor {
  id: string;
  landmarkId: string;
  axis: 'ns' | 'ew';
  fixedCoord: number;
  minBound: number;
  maxBound: number;
}

export interface PedestrianAgent {
  id: string;
  corridorId: string;
  landmarkId: string;
  axis: 'ns' | 'ew';
  dir: 1 | -1;
  fixedCoord: number;
  lateralDodge: number;
  progress: number;
  minBound: number;
  maxBound: number;
  x: number;
  z: number;
  heading: number;
  speed: number;
  walkPhase: number;
  shirtColor: number;
  pantsColor: number;
  skinTone: number;
  accessory: 'none' | 'briefcase' | 'backpack';
}

/**
 * Paved CBD cabro sidewalk corridors flanking landmarks (KICC, Parliament, National Archives,
 * Times Tower, Afya Centre, Uhuru Park, Jamia Mosque) strictly clear of street asphalt and buildings.
 */
export const SIDEWALK_CORRIDORS: SidewalkCorridor[] = [
  // KICC Civic Square North Promenade (Kenyatta Ave south sidewalk overlooking KICC & Parliament)
  {
    id: 'sw-kicc-kenyatta',
    landmarkId: 'kicc',
    axis: 'ew',
    fixedCoord: -48,
    minBound: -115,
    maxBound: 54,
  },
  // KICC West Walkway (between KICC Tower and Parliament Buildings)
  {
    id: 'sw-kicc-west',
    landmarkId: 'kicc',
    axis: 'ns',
    fixedCoord: -61,
    minBound: -44,
    maxBound: 36,
  },
  // KICC East Walkway (between KICC Tower and City Hall)
  {
    id: 'sw-kicc-east',
    landmarkId: 'kicc',
    axis: 'ns',
    fixedCoord: 4,
    minBound: -44,
    maxBound: 36,
  },
  // City Hall Way South Sidewalk (facing KICC Plaza across City Hall Way)
  {
    id: 'sw-kicc-cityhall',
    landmarkId: 'kicc',
    axis: 'ew',
    fixedCoord: 73,
    minBound: -112,
    maxBound: 54,
  },
  // National Archives Frontage Sidewalk along Moi Avenue East
  {
    id: 'sw-archives-moi',
    landmarkId: 'archives',
    axis: 'ns',
    fixedCoord: 108,
    minBound: -44,
    maxBound: 34,
  },
  // Moi Avenue West Sidewalk opposite National Archives
  {
    id: 'sw-moi-west',
    landmarkId: 'archives',
    axis: 'ns',
    fixedCoord: 68,
    minBound: -44,
    maxBound: 34,
  },
  // Times Tower Promenade along Haile Selassie Ave North Sidewalk
  {
    id: 'sw-times-tower',
    landmarkId: 'times-tower',
    axis: 'ew',
    fixedCoord: 162,
    minBound: -115,
    maxBound: 54,
  },
  // Afya Centre / Tom Mboya Matatu Terminus East Sidewalk
  {
    id: 'sw-afya-mboya',
    landmarkId: 'afya-centre',
    axis: 'ns',
    fixedCoord: 234,
    minBound: 76,
    maxBound: 160,
  },
  // Uhuru Park Lakeside & Highway Promenade
  {
    id: 'sw-uhuru-park',
    landmarkId: 'uhuru-park',
    axis: 'ns',
    fixedCoord: -176,
    minBound: -35,
    maxBound: 140,
  },
  // Kenyatta Ave North Sidewalk (Teleposta / Jamia Mosque edge)
  {
    id: 'sw-kenyatta-north',
    landmarkId: 'jamia-mosque',
    axis: 'ew',
    fixedCoord: -95,
    minBound: -112,
    maxBound: 54,
  },
];

const SHIRT_PALETTE = [
  0xe11d48, // crimson
  0x2563eb, // royal blue
  0xf59e0b, // saffron gold
  0x059669, // emerald
  0xf8fafc, // crisp white shirt
  0x7c3aed, // purple
  0x0284c7, // sky blue
  0xea580c, // terracotta
];

const PANTS_PALETTE = [0x1e293b, 0x334155, 0x27272a, 0x3f3f46, 0x172554];
const SKIN_PALETTE = [0x6b3e26, 0x52301e, 0x7d492d, 0x452616, 0x8a5234];

function clampWalkHeading(axis: 'ns' | 'ew', dir: 1 | -1): number {
  if (axis === 'ns') {
    return dir === -1 ? 0 : Math.PI;
  }
  return dir === 1 ? Math.PI / 2 : -Math.PI / 2;
}

/**
 * Generates deterministic pedestrian crowds around KICC and nearby Nairobi CBD landmark sidewalks.
 */
export function createPedestrianCrowd(): PedestrianAgent[] {
  const agents: PedestrianAgent[] = [];
  let idx = 0;

  for (const corridor of SIDEWALK_CORRIDORS) {
    // Concentrate extra pedestrian density around KICC & Archives downtown core
    const count =
      corridor.landmarkId === 'kicc'
        ? 4
        : corridor.landmarkId === 'archives' || corridor.landmarkId === 'afya-centre'
          ? 3
          : 2;
    const span = corridor.maxBound - corridor.minBound;

    for (let k = 0; k < count; k++) {
      const dir: 1 | -1 = (idx + k) % 2 === 0 ? 1 : -1;
      const frac = (k + 0.28 + (idx % 3) * 0.14) / count;
      const progress = corridor.minBound + span * Math.min(0.94, Math.max(0.06, frac));
      const laneSideOffset = (dir === 1 ? 1.15 : -1.15);
      const fixedCoord = corridor.fixedCoord + laneSideOffset;

      const x = corridor.axis === 'ns' ? fixedCoord : progress;
      const z = corridor.axis === 'ns' ? progress : fixedCoord;

      agents.push({
        id: `ped-${corridor.id}-${k}`,
        corridorId: corridor.id,
        landmarkId: corridor.landmarkId,
        axis: corridor.axis,
        dir,
        fixedCoord,
        lateralDodge: 0,
        progress,
        minBound: corridor.minBound,
        maxBound: corridor.maxBound,
        x,
        z,
        heading: clampWalkHeading(corridor.axis, dir),
        speed: 1.35 + (idx % 4) * 0.22,
        walkPhase: idx * 1.1,
        shirtColor: SHIRT_PALETTE[idx % SHIRT_PALETTE.length],
        pantsColor: PANTS_PALETTE[idx % PANTS_PALETTE.length],
        skinTone: SKIN_PALETTE[idx % SKIN_PALETTE.length],
        accessory: idx % 3 === 0 ? 'briefcase' : idx % 3 === 1 ? 'backpack' : 'none',
      });
      idx++;
    }
  }

  return agents;
}

/**
 * Checks whether a point lies inside any static CBD building collider (with safety margin).
 */
export function isPointInsideBuilding(x: number, z: number, margin = 0.8): boolean {
  for (const b of ALL_OBSTACLE_COLLIDERS) {
    if (Math.abs(x - b.x) < b.halfW + margin && Math.abs(z - b.z) < b.halfD + margin) {
      return true;
    }
  }
  return false;
}

/**
 * Advances all sidewalk pedestrian agents along their landmark corridors, syncing walk phase
 * to travel distance and gently sidestepping if a vehicle approaches the curb.
 */
export function stepPedestrianCrowd(
  pedestrians: PedestrianAgent[],
  player: Pick<PlayerVehicleState, 'x' | 'z'>,
  dt: number,
): void {
  const clampedDt = Math.min(Math.max(dt, 0), 0.05);

  for (let i = 0; i < pedestrians.length; i++) {
    const p = pedestrians[i];

    // Check distance to player vehicle so pedestrians step clear of encroaching bumpers
    const dxP = p.x - player.x;
    const dzP = p.z - player.z;
    const distSq = dxP * dxP + dzP * dzP;

    let targetDodge = 0;
    let speedMult = 1.0;

    if (distSq < 9 * 9 && distSq > 0.001) {
      const dist = Math.sqrt(distSq);
      // Push laterally away from vehicle along the perpendicular axis of the sidewalk
      const perpDiff = p.axis === 'ns' ? dxP : dzP;
      targetDodge = (perpDiff >= 0 ? 1 : -1) * Math.min(2.2, (9 - dist) * 0.45);
      if (dist < 4.5) {
        speedMult = 1.35; // Quick brisk step clear
      }
    }

    p.lateralDodge += (targetDodge - p.lateralDodge) * Math.min(1, 5.5 * clampedDt);

    const stepDist = p.speed * speedMult * clampedDt;
    p.progress += p.dir * stepDist;
    p.walkPhase += stepDist * 3.8; // Distance-synced limb swing (no foot skating)

    if (p.progress >= p.maxBound) {
      p.progress = p.maxBound;
      p.dir = -1;
    } else if (p.progress <= p.minBound) {
      p.progress = p.minBound;
      p.dir = 1;
    }

    p.heading = clampWalkHeading(p.axis, p.dir);

    if (p.axis === 'ns') {
      p.x = p.fixedCoord + p.lateralDodge;
      p.z = p.progress;
    } else {
      p.x = p.progress;
      p.z = p.fixedCoord + p.lateralDodge;
    }
  }
}
