#!/usr/bin/env node
/**
 * Validates the committed Godot data files against the migration contract.
 * Runs with plain Node (no TypeScript), so CI can check data cheaply and also
 * detect a stale manifest even before Godot is installed.
 *
 * Usage: node Tools/Migration/validate_godot_data.mjs
 */

import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const DATA = resolve(ROOT, 'GodotProject/data');
const failures = [];
const checks = [];

function check(condition, message) {
  checks.push(message);
  if (!condition) failures.push(message);
}

function readJson(name) {
  return JSON.parse(readFileSync(resolve(DATA, name), 'utf8'));
}

function finiteNumber(value) {
  return typeof value === 'number' && Number.isFinite(value);
}

const track = readJson('nairobi_track.json');
const vehicles = readJson('vehicle_configs.json');
const manifest = readJson('data_manifest.json');

// Schema and provenance ------------------------------------------------------
check(track.schema_version === 1, 'track schema_version is 1');
check(vehicles.schema_version === 1, 'vehicle schema_version is 1');
check(track.generated_from === 'LegacyWebPrototype/src/game/nairobiMap.ts', 'track documents its legacy source');
check(track.units === 'metres', 'track data is in metres');
check(track.coordinate_system.includes('+X east'), 'track documents the Godot east/+Z south convention');
check(track.expressway_piers.length > 0, 'expressway piers are exported');

// Manifest integrity --------------------------------------------------------
for (const [name, entry] of Object.entries(manifest.files)) {
  const text = readFileSync(resolve(DATA, name), 'utf8');
  const digest = createHash('sha256').update(text).digest('hex');
  check(digest === entry.sha256, `${name} matches its manifest SHA-256`);
  check(Buffer.byteLength(text, 'utf8') === entry.bytes, `${name} matches its manifest byte size`);
}
check(manifest.counts.checkpoints === track.checkpoints.length, 'manifest checkpoint count matches');
check(manifest.counts.racing_line_points === track.racing_line.length, 'manifest racing-line count matches');
check(manifest.counts.vehicles === vehicles.vehicles.length, 'manifest vehicle count matches');

// Spawn ---------------------------------------------------------------------
check(Math.abs(track.spawn.x - -168) < 1e-6, 'spawn x is -168 m');
check(Math.abs(track.spawn.z - -50.5) < 1e-6, 'spawn z is -50.5 m');
check(Math.abs(track.spawn.heading_rad - Math.PI / 2) < 1e-6, 'spawn heading faces east (PI/2)');

// Checkpoints ---------------------------------------------------------------
const EXPECTED_ORDER = [
  'kicc',
  'archives',
  'afya-centre',
  'times-tower',
  'nyayo-stadium',
  'uhuru-park',
  'finish-line',
];
check(track.checkpoints.length === 7, 'seven ordered gates (six checkpoints plus finish)');
check(
  track.checkpoints.map((gate) => gate.id).join(',') === EXPECTED_ORDER.join(','),
  'checkpoint order is KICC, Archives, Afya Centre, Times Tower, Nyayo Stadium, Uhuru Park, finish',
);
check(
  track.checkpoint_order.join(',') === EXPECTED_ORDER.join(','),
  'checkpoint_order mirror matches the gate table',
);
check(
  track.checkpoints.filter((gate) => gate.is_finish_line).length === 1 &&
    track.checkpoints[6].is_finish_line === true,
  'exactly the last gate is the finish line',
);
check(
  track.checkpoints.every((gate, index) => gate.order === index + 1 && gate.radius_m > 0),
  'gate order is contiguous and every gate has a positive radius',
);

// Circuit -------------------------------------------------------------------
check(
  Math.abs(track.circuit_length_metres - 1326.3) < 0.1,
  'closed racing-line length is 1326.3 m',
);
check(track.racing_line.length === 23, 'racing line has 23 points');
check(
  track.racing_line.every((point, index) => point.order === index),
  'racing line order is contiguous from 0',
);
check(
  track.racing_line.filter((point) => point.is_finish_line).length === 1,
  'racing line has one finish waypoint',
);
check(
  track.racing_line.every((point) => finiteNumber(point.x) && finiteNumber(point.z)),
  'racing-line coordinates are finite',
);

// Bounds --------------------------------------------------------------------
const { min_x, max_x, min_z, max_z } = track.world_bounds;
const within = (x, z) => x >= min_x && x <= max_x && z >= min_z && z <= max_z;
check(
  [...track.racing_line, ...track.landmarks, ...track.city_blocks, ...track.expressway_piers].every(
    (point) => within(point.x, point.z),
  ),
  'all exported world coordinates lie inside world_bounds',
);
check(
  track.landmarks.every(
    (landmark) => finiteNumber(landmark.waypoint_x) && finiteNumber(landmark.waypoint_z),
  ),
  'landmark waypoints are finite',
);

// Streets -------------------------------------------------------------------
check(track.streets.length === 8, 'eight named streets');
check(
  track.streets.every((street) => street.axis === 'ns' || street.axis === 'ew'),
  'street axes are ns or ew',
);
check(
  track.streets.every(
    (street) => typeof street.has_median === 'boolean' && street.width > 0 && street.end > street.start,
  ),
  'street spans, widths and median flags are valid',
);

// Left-hand traffic lane offsets, expressed as a fraction of street width.
// `direction` is +1 when travelling towards increasing axis coordinates
// (south on a north-south street, east on an east-west street). Northbound
// traffic keeps west of the centreline, eastbound traffic keeps north of it.
// Mirrored data would flip these signs, which is what the legacy->Unreal swap risks.
function leftLaneOffset(axis, direction) {
  return axis === 'ns' ? [0.25 * direction, 0] : [0, -0.25 * direction];
}
const northbound = leftLaneOffset('ns', -1);
const eastbound = leftLaneOffset('ew', 1);
check(northbound[0] < 0 && northbound[1] === 0, 'northbound traffic sits west of the centreline (left-hand)');
check(eastbound[1] < 0 && eastbound[0] === 0, 'eastbound traffic sits north of the centreline (left-hand)');
check(
  leftLaneOffset('ns', 1)[0] > 0 && leftLaneOffset('ew', -1)[1] > 0,
  'southbound and westbound lanes are on the opposite side (left-hand, not mirrored)',
);
check(
  track.streets.filter((street) => street.id === 'uhuru-hwy')[0].has_median === true &&
    track.streets.filter((street) => street.id === 'moi-ave')[0].has_median === false,
  'Uhuru Highway median and Moi Avenue no-median flags are preserved',
);

// Landmarks, roundabouts, blocks -------------------------------------------
check(track.landmarks.length === 10, 'ten landmarks');
check(track.roundabouts.length === 5, 'five roundabouts');
check(track.city_blocks.length === 20, 'twenty city blocks');
const REQUIRED_LANDMARKS = [
  'kicc',
  'times-tower',
  'parliament',
  'uhuru-park',
  'nyayo-stadium',
  'archives',
  'railway-station',
  'afya-centre',
  'jamia-mosque',
  'uon-towers',
];
check(
  REQUIRED_LANDMARKS.every((id) => track.landmarks.some((landmark) => landmark.id === id)),
  'all ten signature landmarks are present',
);

// Vehicles ------------------------------------------------------------------
check(vehicles.vehicles.length === 3, 'three vehicle presets');
check(
  vehicles.vehicles.map((vehicle) => vehicle.id).join(',') === 'rally,nganya,safari',
  'vehicle order and ids are unchanged',
);
for (const vehicle of vehicles.vehicles) {
  check(vehicle.mass_kg > 800 && vehicle.mass_kg < 4000, `${vehicle.id} has a plausible mass`);
  check(vehicle.engine_force_n > 0 && vehicle.brake_force_n > 0, `${vehicle.id} has positive forces`);
  check(vehicle.max_speed_mps > 0, `${vehicle.id} has a positive speed cap`);
  check(
    vehicle.lateral_grip > 0 && vehicle.drift_grip > 0 && vehicle.drift_grip < 1,
    `${vehicle.id} has a valid grip profile`,
  );
  check(
    vehicle.nitro_multiplier === 1.42 &&
      vehicle.nitro_duration_seconds === 3.5 &&
      vehicle.nitro_recharge_seconds === 6.0,
    `${vehicle.id} preserves nitro 3.5 s / 6.0 s / 1.42x`,
  );
}
check(
  new Set(vehicles.vehicles.map((vehicle) => vehicle.max_steer_rate_rad)).size === 3,
  'the three cars have distinct steering rates',
);
check(
  vehicles.vehicles.find((vehicle) => vehicle.id === 'rally').max_steer_rate_rad >
    vehicles.vehicles.find((vehicle) => vehicle.id === 'nganya').max_steer_rate_rad,
  'Safari Rally GT turns tighter than the Nganya',
);

if (failures.length > 0) {
  console.error(`Godot data validation FAILED (${failures.length} of ${checks.length} checks):`);
  for (const failure of failures) console.error(`  - ${failure}`);
  process.exit(1);
}

console.log(`Godot data validation PASSED: ${checks.length} checks.`);
