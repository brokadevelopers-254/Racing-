/**
 * Nairobi map-data migration for Godot 4.
 *
 * Reads the preserved legacy Web prototype (LegacyWebPrototype/src/game/nairobiMap.ts)
 * as the single source of truth and emits Godot-native JSON in METRES. Godot's
 * ground plane already matches the legacy three.js convention:
 *
 *   Legacy / Godot: +X = east, +Z = south, +Y = up, heading 0 = north (-Z)
 *
 * Because the conventions match, no axis swap is performed here. The Unreal CSVs
 * use centimetres with +X north and +Y east; converting them back is lossy and
 * mirrored, so Godot never consumes them. See Documentation/Migration/GATE0_AUDIT.md.
 *
 * Outputs:
 *   GodotProject/data/nairobi_track.json
 *   GodotProject/data/vehicle_configs.json
 *   GodotProject/data/data_manifest.json   (counts + SHA-256 of both files)
 *
 * Run: npx tsx Tools/Migration/export_godot_track_data.ts
 */

import { createHash } from 'node:crypto';
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  CBD_BUILDING_BLOCKS,
  CIRCUIT_CHECKPOINT_IDS,
  CIRCUIT_RACING_WAYPOINTS,
  EXPRESSWAY_PIERS,
  FINISH_LINE,
  NAIROBI_LANDMARKS,
  NAIROBI_ROUNDABOUTS,
  NAIROBI_STREETS,
  PLAYER_SPAWN,
  VEHICLE_PRESETS,
  WORLD_BOUNDS,
} from '../../LegacyWebPrototype/src/game/nairobiMap.ts';
import {
  DOWNFORCE_BY_VEHICLE,
  LEGACY_NITRO,
  SUSPENSION_DAMPING_BY_VEHICLE,
  SUSPENSION_STIFFNESS_BY_VEHICLE,
  brakeForceFor,
  engineForceFor,
  lateralGripFor,
  massFor,
} from './vehicle_derivations.ts';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(HERE, '../..');
const OUT_DIR = resolve(ROOT, 'GodotProject/data');
const SCHEMA_VERSION = 1;
const SOURCE = 'LegacyWebPrototype/src/game/nairobiMap.ts';
const CHECKPOINT_RADIUS_M = 16;
const EXPECTED_CIRCUIT_LENGTH_M = 1326.3;

const errors: string[] = [];

function assertTrue(condition: boolean, message: string): void {
  if (!condition) errors.push(message);
}

function metres(value: number): number {
  return Number(value.toFixed(4));
}

function jsonFile(relativePath: string, value: unknown): string {
  const text = `${JSON.stringify(value, null, 2)}\n`;
  const target = resolve(ROOT, relativePath);
  mkdirSync(dirname(target), { recursive: true });
  writeFileSync(target, text, 'utf8');
  return text;
}

function sha256(text: string): string {
  return createHash('sha256').update(text).digest('hex');
}

function hexColor(value: number): string {
  return `#${value.toString(16).padStart(6, '0')}`;
}

// ---------------------------------------------------------------------------
// Checkpoints: fixed circuit order, gate positions from the racing line where
// the line carries the gate, otherwise the landmark's safe waypoint.
// ---------------------------------------------------------------------------
const checkpoints = CIRCUIT_CHECKPOINT_IDS.map((landmarkId, index) => {
  const landmark = NAIROBI_LANDMARKS.find((entry) => entry.id === landmarkId);
  if (!landmark) {
    errors.push(`Unknown landmark in CIRCUIT_CHECKPOINT_IDS: ${landmarkId}`);
    throw new Error(`Unknown landmark: ${landmarkId}`);
  }
  const waypoint = CIRCUIT_RACING_WAYPOINTS.find((entry) => entry.checkpointId === landmarkId);
  return {
    id: landmarkId,
    order: index + 1,
    landmark_id: landmarkId,
    name: landmark.shortName,
    x: metres(waypoint ? waypoint.x : landmark.waypointX),
    z: metres(waypoint ? waypoint.z : landmark.waypointZ),
    radius_m: CHECKPOINT_RADIUS_M,
    is_finish_line: false,
  };
});

checkpoints.push({
  id: FINISH_LINE.id,
  order: checkpoints.length + 1,
  landmark_id: FINISH_LINE.id,
  name: FINISH_LINE.shortName,
  x: metres(FINISH_LINE.x),
  z: metres(FINISH_LINE.z),
  radius_m: CHECKPOINT_RADIUS_M,
  is_finish_line: true,
});

assertTrue(
  checkpoints.length === CIRCUIT_CHECKPOINT_IDS.length + 1,
  'checkpoint list must contain every circuit gate plus the finish line',
);

// ---------------------------------------------------------------------------
// Racing line and circuit length (closed loop over the ordered waypoints)
// ---------------------------------------------------------------------------
const racingLine = CIRCUIT_RACING_WAYPOINTS.map((waypoint, index) => ({
  order: index,
  x: metres(waypoint.x),
  z: metres(waypoint.z),
  checkpoint_id: waypoint.checkpointId ?? '',
  is_finish_line: waypoint.isFinishLine === true,
  max_speed_kph: waypoint.maxSpeed ?? 45,
}));

let circuitLength = 0;
CIRCUIT_RACING_WAYPOINTS.forEach((waypoint, index) => {
  const next = CIRCUIT_RACING_WAYPOINTS[(index + 1) % CIRCUIT_RACING_WAYPOINTS.length];
  circuitLength += Math.hypot(next.x - waypoint.x, next.z - waypoint.z);
});
const circuitLengthMetres = Number(circuitLength.toFixed(1));

assertTrue(
  Math.abs(circuitLengthMetres - EXPECTED_CIRCUIT_LENGTH_M) < 0.1,
  `circuit length changed: expected ${EXPECTED_CIRCUIT_LENGTH_M} m, got ${circuitLengthMetres} m`,
);

// ---------------------------------------------------------------------------
// World data
// ---------------------------------------------------------------------------
const streets = NAIROBI_STREETS.map((street) => ({
  id: street.id,
  name: street.name,
  swahili_tag: street.swahiliTag,
  axis: street.axis,
  coord: metres(street.coord),
  start: metres(street.start),
  end: metres(street.end),
  width: metres(street.width),
  has_median: street.hasMedian,
  speed_limit_kph: street.speedLimitKmh,
  description: street.description,
}));

const landmarks = NAIROBI_LANDMARKS.map((landmark) => ({
  id: landmark.id,
  name: landmark.name,
  short_name: landmark.shortName,
  district: landmark.district,
  street: landmark.street,
  x: metres(landmark.x),
  z: metres(landmark.z),
  waypoint_x: metres(landmark.waypointX),
  waypoint_z: metres(landmark.waypointZ),
  collider_half_w: metres(landmark.colliderHalfW),
  collider_half_d: metres(landmark.colliderHalfD),
  height: metres(landmark.height),
  color: landmark.color,
  summary: landmark.summary,
  wayfinding_tip: landmark.wayfindingTip,
  lat_e6: Math.round(landmark.lat * 1e6),
  lng_e6: Math.round(landmark.lng * 1e6),
}));

const roundabouts = NAIROBI_ROUNDABOUTS.map((roundabout) => ({
  id: roundabout.id,
  name: roundabout.name,
  x: metres(roundabout.x),
  z: metres(roundabout.z),
  outer_radius: metres(roundabout.outerRadius),
  island_radius: metres(roundabout.islandRadius),
}));

const cityBlocks = CBD_BUILDING_BLOCKS.map((block) => ({
  id: block.id,
  label: block.label ?? '',
  x: metres(block.x),
  z: metres(block.z),
  half_w: metres(block.halfW),
  half_d: metres(block.halfD),
  height: metres(block.height),
}));

const expresswayPiers = EXPRESSWAY_PIERS.map((pier) => ({
  id: pier.id,
  x: metres(pier.x),
  z: metres(pier.z),
  half_w: metres(pier.halfW),
  half_d: metres(pier.halfD),
  height: metres(pier.height),
}));

// ---------------------------------------------------------------------------
// Sanity checks on the data itself (fail the export instead of shipping it)
// ---------------------------------------------------------------------------
const allPoints: Array<[string, number, number]> = [
  ...racingLine.map((point) => ['racing-line', point.x, point.z] as [string, number, number]),
  ...landmarks.map((landmark) => ['landmark', landmark.x, landmark.z] as [string, number, number]),
  ...cityBlocks.map((block) => ['city-block', block.x, block.z] as [string, number, number]),
  ...expresswayPiers.map((pier) => ['expressway-pier', pier.x, pier.z] as [string, number, number]),
];

for (const [kind, x, z] of allPoints) {
  assertTrue(Number.isFinite(x) && Number.isFinite(z), `${kind} has a non-finite coordinate`);
  assertTrue(
    x >= WORLD_BOUNDS.minX - 60 && x <= WORLD_BOUNDS.maxX + 60,
    `${kind} x=${x} lies outside the expected world bounds`,
  );
  assertTrue(
    z >= WORLD_BOUNDS.minZ - 60 && z <= WORLD_BOUNDS.maxZ + 60,
    `${kind} z=${z} lies outside the expected world bounds`,
  );
}

assertTrue(streets.length === 8, `expected 8 streets, got ${streets.length}`);
assertTrue(landmarks.length === 10, `expected 10 landmarks, got ${landmarks.length}`);
assertTrue(roundabouts.length === 5, `expected 5 roundabouts, got ${roundabouts.length}`);
assertTrue(cityBlocks.length === 20, `expected 20 city blocks, got ${cityBlocks.length}`);
assertTrue(
  Math.abs(PLAYER_SPAWN.x - -168) < 1e-6 && Math.abs(PLAYER_SPAWN.z - -50.5) < 1e-6,
  'player spawn moved from the documented (-168, -50.5)',
);

const vehicleIds = VEHICLE_PRESETS.map((preset) => preset.id).join(',');
assertTrue(vehicleIds === 'rally,nganya,safari', `unexpected vehicle preset order: ${vehicleIds}`);

// ---------------------------------------------------------------------------
// Track document
// ---------------------------------------------------------------------------
const track = {
  schema_version: SCHEMA_VERSION,
  generated_from: SOURCE,
  units: 'metres',
  coordinate_system:
    'Godot/three.js convention: +X east, +Z south, +Y up. heading_rad 0 faces north (-Z), +PI/2 faces east (+X).',
  world_bounds: {
    min_x: metres(WORLD_BOUNDS.minX),
    max_x: metres(WORLD_BOUNDS.maxX),
    min_z: metres(WORLD_BOUNDS.minZ),
    max_z: metres(WORLD_BOUNDS.maxZ),
  },
  spawn: {
    x: metres(PLAYER_SPAWN.x),
    z: metres(PLAYER_SPAWN.z),
    y: 0,
    heading_rad: PLAYER_SPAWN.heading,
  },
  finish_line: {
    id: FINISH_LINE.id,
    name: FINISH_LINE.name,
    x: metres(FINISH_LINE.x),
    z: metres(FINISH_LINE.z),
    heading_rad: FINISH_LINE.heading,
    half_width: 16,
    half_depth: 13,
  },
  circuit_length_metres: circuitLengthMetres,
  checkpoint_order: [...CIRCUIT_CHECKPOINT_IDS, FINISH_LINE.id],
  checkpoints,
  racing_line: racingLine,
  streets,
  landmarks,
  roundabouts,
  city_blocks: cityBlocks,
  expressway_piers: expresswayPiers,
};

// ---------------------------------------------------------------------------
// Vehicle document (starting points, not tuned physics)
// ---------------------------------------------------------------------------
const vehicles = VEHICLE_PRESETS.map((preset) => ({
  id: preset.id,
  display_name: preset.name,
  subtitle: preset.subtitle,
  plate: preset.plate,
  mass_kg: massFor(preset.id),
  engine_force_n: engineForceFor(preset.id, preset.accel),
  brake_force_n: brakeForceFor(preset.id),
  max_steer_rate_rad: metres(preset.handling),
  max_speed_mps: metres(preset.maxSpeed),
  max_speed_kph: Math.round(preset.maxSpeed * 3.6),
  lateral_grip: lateralGripFor(preset.driftGrip),
  drift_grip: metres(preset.driftGrip),
  downforce: DOWNFORCE_BY_VEHICLE[preset.id] ?? 1.0,
  suspension_stiffness: SUSPENSION_STIFFNESS_BY_VEHICLE[preset.id] ?? 32,
  suspension_damping: SUSPENSION_DAMPING_BY_VEHICLE[preset.id] ?? 4.2,
  nitro_multiplier: LEGACY_NITRO.multiplier,
  nitro_duration_seconds: LEGACY_NITRO.durationSeconds,
  nitro_recharge_seconds: LEGACY_NITRO.rechargeSeconds,
  primary_color: hexColor(preset.primaryColor),
  accent_color: hexColor(preset.accentColor),
  badge_color: preset.badgeColor,
  legacy: {
    max_speed_mps: preset.maxSpeed,
    accel: preset.accel,
    handling: preset.handling,
    drift_grip: preset.driftGrip,
  },
  tuning_status: 'untuned-starting-point',
}));

const vehicleData = {
  schema_version: SCHEMA_VERSION,
  generated_from: SOURCE,
  note:
    'Legacy TypeScript accel/handling values are arcade integrator parameters, not SI units. ' +
    'Derived forces and suspension values are documented untuned starting points until Gate 2 device tuning.',
  nitro: {
    duration_seconds: LEGACY_NITRO.durationSeconds,
    recharge_seconds: LEGACY_NITRO.rechargeSeconds,
    multiplier: LEGACY_NITRO.multiplier,
  },
  vehicles,
};

if (errors.length > 0) {
  console.error('GODOT DATA EXPORT FAILED:');
  for (const error of errors) console.error(`  - ${error}`);
  process.exit(1);
}

// ---------------------------------------------------------------------------
// Write (deterministic order and formatting so CI can diff the output)
// ---------------------------------------------------------------------------
const trackText = jsonFile('GodotProject/data/nairobi_track.json', track);
const vehicleText = jsonFile('GodotProject/data/vehicle_configs.json', vehicleData);

const manifest = {
  schema_version: SCHEMA_VERSION,
  generated_from: SOURCE,
  generator: 'Tools/Migration/export_godot_track_data.ts',
  coordinate_system: track.coordinate_system,
  counts: {
    checkpoints: checkpoints.length,
    racing_line_points: racingLine.length,
    streets: streets.length,
    landmarks: landmarks.length,
    roundabouts: roundabouts.length,
    city_blocks: cityBlocks.length,
    expressway_piers: expresswayPiers.length,
    vehicles: vehicles.length,
  },
  circuit_length_metres: circuitLengthMetres,
  spawn: track.spawn,
  files: {
    'nairobi_track.json': {
      sha256: sha256(trackText),
      bytes: Buffer.byteLength(trackText, 'utf8'),
    },
    'vehicle_configs.json': {
      sha256: sha256(vehicleText),
      bytes: Buffer.byteLength(vehicleText, 'utf8'),
    },
  },
};

jsonFile('GodotProject/data/data_manifest.json', manifest);

console.log('Godot map-data migration OK');
console.log(`  circuit length: ${circuitLengthMetres} m`);
console.log(
  `  spawn: x=${track.spawn.x} z=${track.spawn.z} heading=${track.spawn.heading_rad} rad (east)`,
);
console.log(
  `  wrote nairobi_track.json (${manifest.files['nairobi_track.json'].bytes} B), ` +
    `vehicle_configs.json (${manifest.files['vehicle_configs.json'].bytes} B), data_manifest.json`,
);
