import { useEffect, useRef } from 'react';
import {
  GAUGE_MAX_KMH,
  GAUGE_MAX_RPM,
  GAUGE_MIN_DEG,
  GAUGE_MIN_RPM,
  GAUGE_REDLINE_KMH,
  GAUGE_SHIFT_RPM,
  GAUGE_SWEEP_DEG,
  RPM_TICKS,
  SPEED_TICKS,
  computeSpeedGaugeMetrics,
  describeGaugeArc,
  polarToCartesian,
  resolveTargetRpm,
  smoothGaugeValue,
} from '../game/speedometer';

interface CircularSpeedometerProps {
  kmh: number;
  rpm?: number | null;
  isBoosting: boolean;
  isDrifting: boolean;
}

const SPEED_ARC_RADIUS = 84;
const RPM_ARC_RADIUS = 43.5;

const SPEED_TRACK_PATH = describeGaugeArc(
  100,
  100,
  SPEED_ARC_RADIUS,
  GAUGE_MIN_DEG,
  GAUGE_MIN_DEG + GAUGE_SWEEP_DEG,
);
const REDLINE_TRACK_PATH = describeGaugeArc(
  100,
  100,
  SPEED_ARC_RADIUS,
  GAUGE_MIN_DEG + GAUGE_SWEEP_DEG * (GAUGE_REDLINE_KMH / GAUGE_MAX_KMH),
  GAUGE_MIN_DEG + GAUGE_SWEEP_DEG,
);
const RPM_TRACK_PATH = describeGaugeArc(
  100,
  100,
  RPM_ARC_RADIUS,
  GAUGE_MIN_DEG,
  GAUGE_MIN_DEG + GAUGE_SWEEP_DEG,
);
const RPM_REDLINE_PATH = describeGaugeArc(
  100,
  100,
  RPM_ARC_RADIUS,
  GAUGE_MIN_DEG +
    GAUGE_SWEEP_DEG * ((GAUGE_SHIFT_RPM - GAUGE_MIN_RPM) / (GAUGE_MAX_RPM - GAUGE_MIN_RPM)),
  GAUGE_MIN_DEG + GAUGE_SWEEP_DEG,
);

export function CircularSpeedometer({
  kmh,
  rpm,
  isBoosting,
  isDrifting,
}: CircularSpeedometerProps) {
  const { rpm: targetRpm, fromTelemetry } = resolveTargetRpm(kmh, rpm);

  const targetRef = useRef({ kmh, rpm: targetRpm, isBoosting });
  targetRef.current = { kmh, rpm: targetRpm, isBoosting };

  const currentRef = useRef({ kmh, rpm: targetRpm });
  const rafRef = useRef<number | null>(null);
  const lastTimeRef = useRef<number>(0);

  const speedGlowPathRef = useRef<SVGPathElement | null>(null);
  const speedFillPathRef = useRef<SVGPathElement | null>(null);
  const speedTipRef = useRef<SVGCircleElement | null>(null);
  const rpmGlowPathRef = useRef<SVGPathElement | null>(null);
  const rpmFillPathRef = useRef<SVGPathElement | null>(null);
  const rpmTipRef = useRef<SVGCircleElement | null>(null);
  const rpmValueTextRef = useRef<SVGTextElement | null>(null);
  const needleGroupRef = useRef<SVGGElement | null>(null);
  const needleBodyRef = useRef<SVGPolygonElement | null>(null);
  const pivotDotRef = useRef<SVGCircleElement | null>(null);

  const applyGaugeDom = (dispKmh: number, dispRpm: number, boost: boolean) => {
    const m = computeSpeedGaugeMetrics(dispKmh, dispRpm, boost);
    const speedPath = describeGaugeArc(100, 100, SPEED_ARC_RADIUS, GAUGE_MIN_DEG, m.speedAngleDeg);
    const rpmPath = describeGaugeArc(100, 100, RPM_ARC_RADIUS, GAUGE_MIN_DEG, m.rpmAngleDeg);
    const tipPos = polarToCartesian(100, 100, SPEED_ARC_RADIUS, m.speedAngleDeg);
    const rpmTipPos = polarToCartesian(100, 100, RPM_ARC_RADIUS, m.rpmAngleDeg);

    if (speedGlowPathRef.current) {
      speedGlowPathRef.current.setAttribute('d', speedPath);
      speedGlowPathRef.current.setAttribute(
        'stroke',
        boost ? '#38bdf8' : m.isRedline ? '#f43f5e' : '#f59e0b',
      );
      speedGlowPathRef.current.style.display = speedPath ? '' : 'none';
    }
    if (speedFillPathRef.current) {
      speedFillPathRef.current.setAttribute('d', speedPath);
      speedFillPathRef.current.setAttribute(
        'stroke',
        boost ? 'url(#nitroSweepGrad)' : 'url(#speedSweepGrad)',
      );
      speedFillPathRef.current.style.display = speedPath ? '' : 'none';
    }
    if (speedTipRef.current) {
      speedTipRef.current.setAttribute('cx', tipPos.x.toFixed(2));
      speedTipRef.current.setAttribute('cy', tipPos.y.toFixed(2));
      speedTipRef.current.setAttribute('fill', boost ? '#e0f2fe' : m.accentColor);
      speedTipRef.current.style.display = m.clampedKmh > 1.5 ? '' : 'none';
    }
    if (rpmGlowPathRef.current) {
      rpmGlowPathRef.current.setAttribute('d', rpmPath);
      rpmGlowPathRef.current.setAttribute('stroke', m.rpmAccentColor);
      rpmGlowPathRef.current.style.display = rpmPath ? '' : 'none';
    }
    if (rpmFillPathRef.current) {
      rpmFillPathRef.current.setAttribute('d', rpmPath);
      rpmFillPathRef.current.setAttribute(
        'stroke',
        boost ? 'url(#nitroSweepGrad)' : 'url(#rpmMicroGrad)',
      );
      rpmFillPathRef.current.style.display = rpmPath ? '' : 'none';
    }
    if (rpmTipRef.current) {
      rpmTipRef.current.setAttribute('cx', rpmTipPos.x.toFixed(2));
      rpmTipRef.current.setAttribute('cy', rpmTipPos.y.toFixed(2));
      rpmTipRef.current.setAttribute('fill', m.rpmAccentColor);
      rpmTipRef.current.style.display = rpmPath ? '' : 'none';
    }
    if (rpmValueTextRef.current) {
      rpmValueTextRef.current.textContent = String(Math.round(m.clampedRpm));
      rpmValueTextRef.current.setAttribute('fill', m.isHighRpmShift ? '#fda4af' : '#e2e8f0');
    }
    if (needleGroupRef.current) {
      needleGroupRef.current.style.transform = `rotate(${m.speedAngleDeg.toFixed(2)}deg)`;
    }
    if (needleBodyRef.current) {
      needleBodyRef.current.setAttribute('fill', boost ? '#38bdf8' : '#ef4444');
    }
    if (pivotDotRef.current) {
      pivotDotRef.current.setAttribute('fill', m.rpmAccentColor);
    }
  };

  useEffect(() => {
    const startLoop = () => {
      if (rafRef.current !== null) return;
      lastTimeRef.current = performance.now();

      const tick = (now: number) => {
        const dt = Math.min(0.1, Math.max(0.001, (now - lastTimeRef.current) / 1000));
        lastTimeRef.current = now;

        const target = targetRef.current;
        const cur = currentRef.current;
        cur.kmh = smoothGaugeValue(cur.kmh, target.kmh, dt, 18);
        cur.rpm = smoothGaugeValue(cur.rpm, target.rpm, dt, 20);

        applyGaugeDom(cur.kmh, cur.rpm, target.isBoosting);

        const settled =
          Math.abs(cur.kmh - target.kmh) < 0.08 && Math.abs(cur.rpm - target.rpm) < 1;
        if (settled) {
          cur.kmh = target.kmh;
          cur.rpm = target.rpm;
          applyGaugeDom(cur.kmh, cur.rpm, target.isBoosting);
          rafRef.current = null;
          return;
        }

        rafRef.current = window.requestAnimationFrame(tick);
      };

      rafRef.current = window.requestAnimationFrame(tick);
    };

    applyGaugeDom(currentRef.current.kmh, currentRef.current.rpm, isBoosting);
    if (
      Math.abs(currentRef.current.kmh - kmh) >= 0.08 ||
      Math.abs(currentRef.current.rpm - targetRpm) >= 1
    ) {
      startLoop();
    }
  }, [kmh, targetRpm, isBoosting]);

  useEffect(() => {
    return () => {
      if (rafRef.current !== null) {
        window.cancelAnimationFrame(rafRef.current);
        rafRef.current = null;
      }
    };
  }, []);

  const initialMetrics = computeSpeedGaugeMetrics(kmh, targetRpm, isBoosting);
  const initialSpeedPath = describeGaugeArc(
    100,
    100,
    SPEED_ARC_RADIUS,
    GAUGE_MIN_DEG,
    initialMetrics.speedAngleDeg,
  );
  const initialRpmPath = describeGaugeArc(
    100,
    100,
    RPM_ARC_RADIUS,
    GAUGE_MIN_DEG,
    initialMetrics.rpmAngleDeg,
  );
  const initialTipPos = polarToCartesian(100, 100, SPEED_ARC_RADIUS, initialMetrics.speedAngleDeg);
  const initialRpmTipPos = polarToCartesian(100, 100, RPM_ARC_RADIUS, initialMetrics.rpmAngleDeg);

  return (
    <div
      data-testid="circular-speed-gauge"
      data-rpm-source={fromTelemetry ? 'telemetry' : 'derived'}
      aria-label={`Speedometer: ${kmh} km/h, ${Math.round(targetRpm)} RPM`}
      className="relative w-[66px] h-[66px] sm:w-28 sm:h-28 md:w-28 md:h-28 [@media(max-height:480px)]:w-20 [@media(max-height:480px)]:h-20 lg:w-40 lg:h-40 shrink-0"
    >
      <svg viewBox="0 0 200 200" className="w-full h-full overflow-visible">
        <defs>
          <radialGradient id="dialFaceGrad" cx="50%" cy="46%" r="54%">
            <stop offset="0%" stopColor="rgba(22, 34, 49, 0.42)" />
            <stop offset="72%" stopColor="rgba(10, 16, 26, 0.56)" />
            <stop offset="100%" stopColor="rgba(6, 10, 16, 0.68)" />
          </radialGradient>
          <linearGradient id="bezelRingGrad" x1="0%" y1="0%" x2="100%" y2="100%">
            <stop offset="0%" stopColor="rgba(255,255,255,0.34)" />
            <stop offset="50%" stopColor="rgba(148,163,184,0.14)" />
            <stop offset="100%" stopColor="rgba(255,255,255,0.22)" />
          </linearGradient>
          <linearGradient id="speedSweepGrad" x1="0%" y1="100%" x2="100%" y2="0%">
            <stop offset="0%" stopColor="#10b981" />
            <stop offset="48%" stopColor="#f59e0b" />
            <stop offset="82%" stopColor="#f97316" />
            <stop offset="100%" stopColor="#f43f5e" />
          </linearGradient>
          <linearGradient id="nitroSweepGrad" x1="0%" y1="100%" x2="100%" y2="0%">
            <stop offset="0%" stopColor="#06b6d4" />
            <stop offset="55%" stopColor="#38bdf8" />
            <stop offset="100%" stopColor="#facc15" />
          </linearGradient>
          <linearGradient id="rpmMicroGrad" x1="0%" y1="100%" x2="100%" y2="0%">
            <stop offset="0%" stopColor="#34d399" />
            <stop offset="68%" stopColor="#fbbf24" />
            <stop offset="100%" stopColor="#f43f5e" />
          </linearGradient>
        </defs>

        {/* Outer Machined Bezel & Dial Plate */}
        <circle
          cx="100"
          cy="100"
          r="95"
          fill="url(#dialFaceGrad)"
          stroke="url(#bezelRingGrad)"
          strokeWidth="2.4"
        />
        <circle
          cx="100"
          cy="100"
          r="89.5"
          fill="none"
          stroke="rgba(255,255,255,0.08)"
          strokeWidth="1"
        />
        <circle
          cx="100"
          cy="100"
          r="50.5"
          fill="none"
          stroke="rgba(255,255,255,0.07)"
          strokeWidth="0.9"
          strokeDasharray="3 4"
        />

        {/* Background Velocity Track + High-Speed Redline Segment */}
        <path
          d={SPEED_TRACK_PATH}
          fill="none"
          stroke="rgba(30,41,59,0.85)"
          strokeWidth="8.5"
          strokeLinecap="round"
        />
        <path
          d={REDLINE_TRACK_PATH}
          fill="none"
          stroke="rgba(244,63,94,0.3)"
          strokeWidth="8.5"
          strokeLinecap="round"
        />

        {/* Dynamic Velocity Glow, Primary Arc & Leading Edge Indicator */}
        <path
          ref={speedGlowPathRef}
          d={initialSpeedPath}
          fill="none"
          stroke={isBoosting ? '#38bdf8' : initialMetrics.isRedline ? '#f43f5e' : '#f59e0b'}
          strokeOpacity="0.26"
          strokeWidth="14"
          strokeLinecap="round"
          style={{ display: initialSpeedPath ? '' : 'none' }}
        />
        <path
          ref={speedFillPathRef}
          d={initialSpeedPath}
          fill="none"
          stroke={isBoosting ? 'url(#nitroSweepGrad)' : 'url(#speedSweepGrad)'}
          strokeWidth="8.5"
          strokeLinecap="round"
          style={{ display: initialSpeedPath ? '' : 'none' }}
        />
        <circle
          ref={speedTipRef}
          cx={initialTipPos.x.toFixed(2)}
          cy={initialTipPos.y.toFixed(2)}
          r="4.2"
          fill={isBoosting ? '#e0f2fe' : initialMetrics.accentColor}
          stroke="#0f172a"
          strokeWidth="1.2"
          style={{ display: initialMetrics.clampedKmh > 1.5 ? '' : 'none' }}
        />

        {/* Secondary Inner Engine RPM Tachometer Arc + Shift Redline */}
        <path
          d={RPM_TRACK_PATH}
          fill="none"
          stroke="rgba(30,41,59,0.85)"
          strokeWidth="4.4"
          strokeLinecap="round"
        />
        <path
          d={RPM_REDLINE_PATH}
          fill="none"
          stroke="rgba(244,63,94,0.34)"
          strokeWidth="4.4"
          strokeLinecap="round"
        />
        <path
          ref={rpmGlowPathRef}
          d={initialRpmPath}
          fill="none"
          stroke={initialMetrics.rpmAccentColor}
          strokeOpacity="0.26"
          strokeWidth="8.5"
          strokeLinecap="round"
          style={{ display: initialRpmPath ? '' : 'none' }}
        />
        <path
          ref={rpmFillPathRef}
          data-testid="rpm-gauge-arc"
          d={initialRpmPath}
          fill="none"
          stroke={isBoosting ? 'url(#nitroSweepGrad)' : 'url(#rpmMicroGrad)'}
          strokeWidth="4.4"
          strokeLinecap="round"
          style={{ display: initialRpmPath ? '' : 'none' }}
        />
        <circle
          ref={rpmTipRef}
          cx={initialRpmTipPos.x.toFixed(2)}
          cy={initialRpmTipPos.y.toFixed(2)}
          r="2.6"
          fill={initialMetrics.rpmAccentColor}
          stroke="#0f172a"
          strokeWidth="0.9"
          style={{ display: initialRpmPath ? '' : 'none' }}
        />

        {/* Inner Tachometer Graduation Ticks (1k–8k RPM) */}
        {RPM_TICKS.map((kVal) => {
          const tickRpm = kVal * 1000;
          const ratio = (tickRpm - GAUGE_MIN_RPM) / (GAUGE_MAX_RPM - GAUGE_MIN_RPM);
          const ang = GAUGE_MIN_DEG + GAUGE_SWEEP_DEG * ratio;
          const p1 = polarToCartesian(100, 100, 39.8, ang);
          const p2 = polarToCartesian(100, 100, 36.2, ang);
          const isShiftZone = tickRpm >= GAUGE_SHIFT_RPM;
          const isLit = targetRpm >= tickRpm;

          return (
            <line
              key={kVal}
              x1={p1.x.toFixed(2)}
              y1={p1.y.toFixed(2)}
              x2={p2.x.toFixed(2)}
              y2={p2.y.toFixed(2)}
              stroke={
                isLit
                  ? isShiftZone
                    ? '#fb7185'
                    : '#fde68a'
                  : isShiftZone
                    ? 'rgba(244,63,94,0.52)'
                    : 'rgba(148,163,184,0.38)'
              }
              strokeWidth="1.2"
              strokeLinecap="round"
            />
          );
        })}

        {/* Graduated Outer Tick Marks & Radial Speed Numerals */}
        {SPEED_TICKS.map((tickVal) => {
          const ratio = tickVal / GAUGE_MAX_KMH;
          const ang = GAUGE_MIN_DEG + GAUGE_SWEEP_DEG * ratio;
          const isMajor = tickVal % 40 === 0;
          const isMid = !isMajor && tickVal % 20 === 0;
          const isRedZone = tickVal >= GAUGE_REDLINE_KMH;
          const isLit = kmh >= tickVal && kmh > 0;

          const outerR = 77;
          const innerR = isMajor ? 68 : isMid ? 71 : 73.5;
          const p1 = polarToCartesian(100, 100, outerR, ang);
          const p2 = polarToCartesian(100, 100, innerR, ang);
          const labelPos = isMajor ? polarToCartesian(100, 100, 58.5, ang) : null;

          return (
            <g key={tickVal}>
              <line
                x1={p1.x.toFixed(2)}
                y1={p1.y.toFixed(2)}
                x2={p2.x.toFixed(2)}
                y2={p2.y.toFixed(2)}
                stroke={
                  isLit
                    ? isBoosting
                      ? '#7dd3fc'
                      : isRedZone
                        ? '#fb7185'
                        : '#fde68a'
                    : isRedZone
                      ? 'rgba(244,63,94,0.55)'
                      : isMajor
                        ? 'rgba(226,232,240,0.68)'
                        : 'rgba(148,163,184,0.34)'
                }
                strokeWidth={isMajor ? 2.2 : isMid ? 1.4 : 1}
                strokeLinecap="round"
              />
              {labelPos && (
                <text
                  x={labelPos.x.toFixed(2)}
                  y={labelPos.y.toFixed(2)}
                  textAnchor="middle"
                  dominantBaseline="central"
                  fill={
                    isLit
                      ? '#ffffff'
                      : isRedZone
                        ? '#fda4af'
                        : 'rgba(148,163,184,0.88)'
                  }
                  fontSize="9"
                  fontWeight="700"
                  fontFamily="JetBrains Mono, monospace"
                >
                  {tickVal}
                </text>
              )}
            </g>
          );
        })}

        {/* Sweeping Mechanical Velocity Needle (Interpolated at 60Hz) */}
        <g
          ref={needleGroupRef}
          style={{
            transform: `rotate(${initialMetrics.speedAngleDeg.toFixed(2)}deg)`,
            transformOrigin: '100px 100px',
          }}
        >
          <polygon
            ref={needleBodyRef}
            points="84,97.8 175,99.3 175,100.7 84,102.2"
            fill={isBoosting ? '#38bdf8' : '#ef4444'}
          />
          <polygon
            points="104,98.9 173,99.6 173,100.4 104,101.1"
            fill="#ffffff"
            fillOpacity="0.9"
          />
        </g>

        {/* Numeric Engine RPM Readout inside Inner Tachometer Pocket */}
        <g className="pointer-events-none select-none">
          <text
            ref={rpmValueTextRef}
            data-testid="rpm-gauge-value"
            x="100"
            y="72"
            textAnchor="middle"
            dominantBaseline="central"
            fill={initialMetrics.isHighRpmShift ? '#fda4af' : '#e2e8f0'}
            stroke="rgba(6, 10, 16, 0.88)"
            strokeWidth="3"
            paintOrder="stroke"
            fontSize="12"
            fontWeight="700"
            fontFamily="JetBrains Mono, monospace"
          >
            {Math.round(initialMetrics.clampedRpm)}
          </text>
          <text
            x="100"
            y="82.5"
            textAnchor="middle"
            dominantBaseline="central"
            fill="rgba(148, 163, 184, 0.92)"
            stroke="rgba(6, 10, 16, 0.85)"
            strokeWidth="2"
            paintOrder="stroke"
            fontSize="6.4"
            fontWeight="700"
            letterSpacing="1.2"
            fontFamily="Plus Jakarta Sans, sans-serif"
          >
            RPM
          </text>
        </g>

        {/* Center Machined Pivot Cap */}
        <circle cx="100" cy="100" r="10.5" fill="#0f172a" stroke="#475569" strokeWidth="2" />
        <circle
          ref={pivotDotRef}
          cx="100"
          cy="100"
          r="4.5"
          fill={initialMetrics.rpmAccentColor}
        />
      </svg>

      {/* Integrated Digital Velocity Readout in Lower Dial Throat */}
      <div className="absolute inset-x-0 bottom-1 sm:bottom-2 lg:bottom-2.5 flex flex-col items-center pointer-events-none">
        <span
          data-testid="speed-gauge-value"
          className={`text-[15px] sm:text-2xl lg:text-[28px] font-bold leading-none tabular-nums ${
            isBoosting
              ? 'text-sky-300'
              : kmh >= 220
                ? 'text-amber-300'
                : isDrifting
                  ? 'text-amber-200'
                  : 'text-white'
          }`}
          style={{ fontFamily: 'Chakra Petch, sans-serif' }}
        >
          {kmh}
        </span>
        <span className="text-[7px] sm:text-[8.5px] lg:text-[9px] font-bold uppercase tracking-[0.16em] sm:tracking-[0.2em] text-slate-300/90 mt-0.5 leading-none">
          KM/H
        </span>
      </div>
    </div>
  );
}
