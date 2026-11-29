export const GAUGE_MIN_DEG = 140;
export const GAUGE_SWEEP_DEG = 260;
export const GAUGE_MAX_KMH = 320;
export const GAUGE_MIN_RPM = 800;
export const GAUGE_MAX_RPM = 8500;
export const GAUGE_REDLINE_KMH = 240;
export const GAUGE_OPTIMAL_SHIFT_RPM = 6500;
export const GAUGE_SHIFT_RPM = 7200;

export const SPEED_TICKS = Array.from({ length: 33 }, (_, i) => i * 10);
export const RPM_TICKS = [1, 2, 3, 4, 5, 6, 7, 8] as const;
export const GEAR_RPM_SEGMENTS = [2000, 3500, 5000, 6500, 7200] as const;

export const GEAR_RATIOS: Record<string, number> = {
  R: 3.15,
  N: 0,
  '1': 3.42,
  '2': 2.18,
  '3': 1.54,
  '4': 1.18,
  '5': 0.94,
  '6': 0.78,
};

const GEAR_SPEED_BANDS: Record<string, [number, number]> = {
  R: [0, 45],
  '1': [0, 43],
  '2': [31, 79],
  '3': [57, 119],
  '4': [85, 158],
  '5': [114, 198],
  '6': [142, 270],
};

export type ShiftZoneState = 'idle' | 'cruise' | 'powerband' | 'optimal' | 'redline';
export type PowerEfficiencyLabel = 'IDLE' | 'BRAKE' | 'COAST' | 'LOW' | 'OPTIMAL' | 'PEAK';

export interface SpeedGaugeMetrics {
  clampedKmh: number;
  clampedRpm: number;
  speedRatio: number;
  rpmRatio: number;
  speedAngleDeg: number;
  rpmAngleDeg: number;
  isRedline: boolean;
  isHighRpmShift: boolean;
  accentColor: string;
  rpmAccentColor: string;
}

export interface GearIndicatorMetrics {
  gear: string;
  clampedRpm: number;
  rpmRatio: number;
  fromTelemetry: boolean;
  shiftZone: ShiftZoneState;
  isOptimalShift: boolean;
  isRedlineShift: boolean;
  litSegments: number;
  promptLabel: string;
  gearRatio: number;
  gearRatioLabel: string;
  engineEfficiencyPct: number;
  efficiencyLabel: PowerEfficiencyLabel;
}

export function polarToCartesian(
  cx: number,
  cy: number,
  r: number,
  angleDeg: number,
): { x: number; y: number } {
  const rad = (angleDeg * Math.PI) / 180;
  return {
    x: cx + r * Math.cos(rad),
    y: cy + r * Math.sin(rad),
  };
}

export function describeGaugeArc(
  cx: number,
  cy: number,
  r: number,
  startDeg: number,
  endDeg: number,
): string {
  if (endDeg <= startDeg + 0.25) return '';
  const largeArc = endDeg - startDeg > 180 ? 1 : 0;
  const start = polarToCartesian(cx, cy, r, startDeg);
  const end = polarToCartesian(cx, cy, r, endDeg);
  return `M ${start.x.toFixed(2)} ${start.y.toFixed(2)} A ${r} ${r} 0 ${largeArc} 1 ${end.x.toFixed(2)} ${end.y.toFixed(2)}`;
}

/**
 * Resolves the target engine RPM from live canvas telemetry when present,
 * falling back to a gear-stepped speed rev curve if RPM telemetry is absent.
 */
export function resolveTargetRpm(
  kmh: number,
  telemetryRpm?: number | null,
): { rpm: number; fromTelemetry: boolean } {
  if (typeof telemetryRpm === 'number' && Number.isFinite(telemetryRpm)) {
    return {
      rpm: Math.max(GAUGE_MIN_RPM, Math.min(GAUGE_MAX_RPM, telemetryRpm)),
      fromTelemetry: true,
    };
  }
  const safeKmh = Math.max(0, Math.min(GAUGE_MAX_KMH, Number.isFinite(kmh) ? kmh : 0));
  if (safeKmh < 1) {
    return { rpm: 950, fromTelemetry: false };
  }
  const gearBand = 48;
  const gearProgress = (safeKmh % gearBand) / gearBand;
  const baseLoad = Math.min(1, safeKmh / 240);
  const estimated = 2200 + gearProgress * 4300 + baseLoad * 1800;
  return {
    rpm: Math.round(Math.max(GAUGE_MIN_RPM, Math.min(GAUGE_MAX_RPM, estimated))),
    fromTelemetry: false,
  };
}

export function computeSpeedGaugeMetrics(
  kmh: number,
  rpm: number,
  isBoosting: boolean,
): SpeedGaugeMetrics {
  const clampedKmh = Math.max(0, Math.min(GAUGE_MAX_KMH, Number.isFinite(kmh) ? kmh : 0));
  const clampedRpm = Math.max(
    GAUGE_MIN_RPM,
    Math.min(GAUGE_MAX_RPM, Number.isFinite(rpm) ? rpm : GAUGE_MIN_RPM),
  );
  const speedRatio = clampedKmh / GAUGE_MAX_KMH;
  const rpmRatio = (clampedRpm - GAUGE_MIN_RPM) / (GAUGE_MAX_RPM - GAUGE_MIN_RPM);
  const speedAngleDeg = GAUGE_MIN_DEG + GAUGE_SWEEP_DEG * speedRatio;
  const rpmAngleDeg = GAUGE_MIN_DEG + GAUGE_SWEEP_DEG * rpmRatio;
  const isRedline = clampedKmh >= GAUGE_REDLINE_KMH;
  const isHighRpmShift = clampedRpm >= GAUGE_SHIFT_RPM;

  const accentColor = isBoosting
    ? '#38bdf8'
    : isRedline
      ? '#f43f5e'
      : clampedKmh >= 150
        ? '#f59e0b'
        : '#10b981';

  const rpmAccentColor = isBoosting
    ? '#38bdf8'
    : isHighRpmShift
      ? '#f43f5e'
      : clampedRpm >= 4800
        ? '#fbbf24'
        : '#34d399';

  return {
    clampedKmh,
    clampedRpm,
    speedRatio,
    rpmRatio,
    speedAngleDeg,
    rpmAngleDeg,
    isRedline,
    isHighRpmShift,
    accentColor,
    rpmAccentColor,
  };
}

/**
 * Exponentially damped interpolation between 15Hz telemetry updates so
 * the needle, speed arc, and inner RPM arc sweep smoothly at display refresh rate.
 */
export function smoothGaugeValue(
  current: number,
  target: number,
  dt: number,
  stiffness = 18,
): number {
  if (!Number.isFinite(current) || !Number.isFinite(target)) return 0;
  const safeDt = Math.max(0, Math.min(0.1, dt));
  const alpha = 1 - Math.exp(-stiffness * safeDt);
  const next = current + (target - current) * alpha;
  return Math.abs(target - next) < 0.05 ? target : next;
}

function deriveGearFromSpeedAndRpm(kmh: number, rpm: number): string {
  const safeKmh = Math.max(0, Number.isFinite(kmh) ? kmh : 0);
  if (safeKmh < 1 && rpm < 1600) return 'N';
  if (safeKmh < 43) return '1';
  if (safeKmh < 79) return '2';
  if (safeKmh < 119) return '3';
  if (safeKmh < 158) return '4';
  if (safeKmh < 198) return '5';
  return '6';
}

export function computeGearIndicatorMetrics(params: {
  kmh: number;
  rpm?: number | null;
  telemetryGear?: string | null;
  isBoosting?: boolean;
  throttle?: boolean;
  isBraking?: boolean;
}): GearIndicatorMetrics {
  const { kmh, rpm, telemetryGear, isBoosting = false, throttle, isBraking = false } = params;
  const safeKmh = Math.max(0, Number.isFinite(kmh) ? kmh : 0);
  const { rpm: clampedRpm, fromTelemetry } = resolveTargetRpm(safeKmh, rpm);
  const rpmRatio = Math.max(
    0,
    Math.min(1, (clampedRpm - GAUGE_MIN_RPM) / (GAUGE_MAX_RPM - GAUGE_MIN_RPM)),
  );

  let gear: string;
  if (telemetryGear === 'R') {
    gear = 'R';
  } else if (telemetryGear && ['1', '2', '3', '4', '5', '6'].includes(telemetryGear)) {
    gear = telemetryGear;
  } else if (telemetryGear === 'N' && safeKmh < 2) {
    gear = 'N';
  } else {
    gear = deriveGearFromSpeedAndRpm(safeKmh, clampedRpm);
  }

  let isOptimalShift = false;
  let isRedlineShift = false;
  let shiftZone: ShiftZoneState = 'idle';

  if (gear === 'N') {
    shiftZone = clampedRpm >= 3500 ? 'powerband' : 'idle';
  } else if (gear === 'R') {
    shiftZone = clampedRpm >= 4800 ? 'powerband' : 'cruise';
  } else if (gear === '6') {
    isRedlineShift = clampedRpm >= GAUGE_SHIFT_RPM;
    isOptimalShift = isRedlineShift;
    shiftZone = isRedlineShift
      ? 'redline'
      : clampedRpm >= 4500
        ? 'powerband'
        : clampedRpm >= 1600
          ? 'cruise'
          : 'idle';
  } else {
    isRedlineShift = clampedRpm >= GAUGE_SHIFT_RPM;
    isOptimalShift = clampedRpm >= GAUGE_OPTIMAL_SHIFT_RPM;
    shiftZone = isRedlineShift
      ? 'redline'
      : isOptimalShift
        ? 'optimal'
        : clampedRpm >= 4500
          ? 'powerband'
          : clampedRpm >= 1600
            ? 'cruise'
            : 'idle';
  }

  const litSegments = GEAR_RPM_SEGMENTS.filter((threshold) => clampedRpm >= threshold).length;

  const promptLabel =
    gear === 'R'
      ? 'REV'
      : gear === 'N'
        ? 'IDLE'
        : isRedlineShift
          ? gear === '6'
            ? 'LIMIT'
            : 'SHIFT'
          : isOptimalShift
            ? 'SHIFT'
            : isBoosting
              ? 'BOOST'
              : 'DRIVE';

  const gearRatio = GEAR_RATIOS[gear] ?? 0;
  const gearRatioLabel = gearRatio > 0 ? `${gearRatio.toFixed(2)}:1` : '—';

  const activeThrottle =
    throttle !== undefined ? throttle : safeKmh >= 2 && clampedRpm >= 2600;

  let engineEfficiencyPct = 0;
  let efficiencyLabel: PowerEfficiencyLabel = 'IDLE';

  if (gear === 'N') {
    engineEfficiencyPct = activeThrottle ? 14 : 0;
    efficiencyLabel = 'IDLE';
  } else {
    // Powerband torque efficiency peaks in 4200–6600 RPM, tapers at lugging or over-rev
    let rpmCurveFactor: number;
    if (clampedRpm < 4200) {
      const t = Math.max(0, (clampedRpm - GAUGE_MIN_RPM) / (4200 - GAUGE_MIN_RPM));
      rpmCurveFactor = 0.45 + 0.55 * t;
    } else if (clampedRpm <= 6600) {
      rpmCurveFactor = 1.0;
    } else {
      const over = Math.min(1, (clampedRpm - 6600) / (GAUGE_MAX_RPM - 6600));
      rpmCurveFactor = 1.0 - 0.22 * over;
    }

    // Speed-to-gear matching efficiency
    const [bandMin, bandMax] = GEAR_SPEED_BANDS[gear] ?? [0, 80];
    const bandPos = (safeKmh - bandMin) / Math.max(1, bandMax - bandMin);
    let speedMatchFactor = 1.0;
    if (bandPos < 0) {
      speedMatchFactor = Math.max(0.55, 0.9 + bandPos * 0.5);
    } else if (bandPos < 0.2) {
      speedMatchFactor = 0.72 + (bandPos / 0.2) * 0.26;
    } else if (bandPos > 1.0) {
      speedMatchFactor = Math.max(0.68, 0.96 - (bandPos - 1.0) * 0.4);
    } else {
      speedMatchFactor = 0.95 + 0.05 * Math.sin(Math.min(1, bandPos) * Math.PI);
    }

    const throttleFactor = isBraking
      ? 0.22
      : activeThrottle || isBoosting
        ? isBoosting
          ? 1.0
          : 0.97
        : 0.56;

    const rawEff = rpmCurveFactor * speedMatchFactor * throttleFactor * 100;
    engineEfficiencyPct = Math.round(Math.max(4, Math.min(99, rawEff)));

    efficiencyLabel = isBraking
      ? 'BRAKE'
      : !activeThrottle && !isBoosting
        ? 'COAST'
        : engineEfficiencyPct >= 85
          ? 'PEAK'
          : engineEfficiencyPct >= 65
            ? 'OPTIMAL'
            : 'LOW';
  }

  return {
    gear,
    clampedRpm,
    rpmRatio,
    fromTelemetry,
    shiftZone,
    isOptimalShift,
    isRedlineShift,
    litSegments,
    promptLabel,
    gearRatio,
    gearRatioLabel,
    engineEfficiencyPct,
    efficiencyLabel,
  };
}
