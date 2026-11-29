/**
 * Shared vehicle tuning derivations for the migration exporters.
 *
 * The legacy `VehiclePreset.accel` and `handling` values are parameters of a 2D
 * arcade integrator (metres/second² and radians/second), NOT Newtons, torque or
 * mass. They must never be presented as physical units. This module documents the
 * one place where they are converted into starting points for a 3D controller.
 *
 * Every value below is an UNTUNED starting point. Gate 2 of the Godot migration
 * tunes them against measured in-game speeds and braking distances.
 */

export const LEGACY_NITRO = {
  durationSeconds: 3.5,
  rechargeSeconds: 6.0,
  multiplier: 1.42,
} as const;

/** Curb weights retained from the Unreal migration; plausible arcade masses. */
export const SUGGESTED_MASS_KG: Record<string, number> = {
  rally: 1380,
  nganya: 2050,
  safari: 2320,
};

/**
 * Fraction of the legacy 2D acceleration parameter used as a 3D force budget.
 * The legacy integrator adds `accel` metres/second² directly; a real force must
 * be scaled by mass, and the raw value would be absurdly snappy in 3D.
 */
export const ARCADE_ACCEL_SCALE = 0.25;

/** Fraction of the legacy 58 m/s² brake deceleration used as a force budget. */
export const ARCADE_BRAKE_SCALE = 0.25;

/** Aero/downforce multiplier, unitless arcade grip multiplier (untuned). */
export const DOWNFORCE_BY_VEHICLE: Record<string, number> = {
  rally: 1.4,
  nganya: 1.0,
  safari: 1.25,
};

/** Suspension spring rate in N/mm equivalent (untuned arcade scale). */
export const SUSPENSION_STIFFNESS_BY_VEHICLE: Record<string, number> = {
  rally: 38,
  nganya: 30,
  safari: 34,
};

/** Suspension damping in N·s/mm equivalent (untuned arcade scale). */
export const SUSPENSION_DAMPING_BY_VEHICLE: Record<string, number> = {
  rally: 4.6,
  nganya: 4.0,
  safari: 4.4,
};

export function massFor(id: string): number {
  return SUGGESTED_MASS_KG[id] ?? 1500;
}

export function engineForceFor(id: string, legacyAccel: number): number {
  return Math.round(massFor(id) * legacyAccel * ARCADE_ACCEL_SCALE);
}

export function brakeForceFor(id: string): number {
  return Math.round(massFor(id) * 58 * ARCADE_BRAKE_SCALE);
}

/** Legacy lateral damping at full grip: gripDamping = 10.5 * driftGrip. */
export function lateralGripFor(legacyDriftGrip: number): number {
  return Number((10.5 * legacyDriftGrip).toFixed(2));
}
