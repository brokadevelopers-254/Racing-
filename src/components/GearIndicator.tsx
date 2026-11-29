import { useState } from 'react';
import { GEAR_RPM_SEGMENTS, computeGearIndicatorMetrics } from '../game/speedometer';

interface GearIndicatorProps {
  kmh: number;
  rpm?: number | null;
  gear?: string | null;
  isBoosting: boolean;
  throttle?: boolean;
  isBraking?: boolean;
}

export function GearIndicator({
  kmh,
  rpm,
  gear,
  isBoosting,
  throttle,
  isBraking = false,
}: GearIndicatorProps) {
  const [pinnedTooltip, setPinnedTooltip] = useState(false);

  const m = computeGearIndicatorMetrics({
    kmh,
    rpm,
    telemetryGear: gear,
    isBoosting,
    throttle,
    isBraking,
  });

  const containerStyleClass = m.isRedlineShift
    ? 'gear-flash-redline border-rose-400/90'
    : m.isOptimalShift
      ? 'gear-flash-optimal border-amber-300/90'
      : isBoosting
        ? 'border-sky-400/70 bg-sky-950/45 shadow-[inset_0_0_10px_rgba(56,189,248,0.16)]'
        : m.shiftZone === 'powerband'
          ? 'border-amber-400/45 bg-slate-950/60'
          : m.shiftZone === 'cruise'
            ? 'border-emerald-400/35 bg-slate-950/60'
            : 'border-white/20 bg-slate-950/60';

  const gearNumeralColor = m.isRedlineShift
    ? 'text-rose-200'
    : m.isOptimalShift
      ? 'text-amber-200'
      : isBoosting
        ? 'text-sky-200'
        : m.gear === 'R'
          ? 'text-rose-300'
          : m.gear === 'N'
            ? 'text-slate-300'
            : m.shiftZone === 'powerband'
              ? 'text-amber-300'
              : 'text-emerald-300';

  const promptBadgeColor = m.isRedlineShift
    ? 'text-rose-300'
    : m.isOptimalShift
      ? 'text-amber-200'
      : isBoosting
        ? 'text-sky-300'
        : 'text-slate-400';

  const effColorClass = isBoosting
    ? 'text-sky-300'
    : m.engineEfficiencyPct >= 85
      ? 'text-emerald-300'
      : m.engineEfficiencyPct >= 65
        ? 'text-amber-300'
        : 'text-slate-300';

  const effBarColorClass = isBoosting
    ? 'bg-sky-400'
    : m.engineEfficiencyPct >= 85
      ? 'bg-emerald-400'
      : m.engineEfficiencyPct >= 65
        ? 'bg-amber-400'
        : 'bg-slate-400';

  const throttleStateText = isBraking ? 'BRAKE' : isBoosting ? 'BOOST' : throttle ? 'ON' : 'OFF';

  return (
    <div
      data-testid="gear-indicator"
      data-gear={m.gear}
      data-rpm-source={m.fromTelemetry ? 'telemetry' : 'derived'}
      data-shift-state={m.shiftZone}
      data-optimal-shift={m.isOptimalShift ? 'true' : 'false'}
      data-gear-ratio={m.gearRatioLabel}
      data-power-efficiency={m.engineEfficiencyPct}
      data-efficiency-label={m.efficiencyLabel}
      role="group"
      aria-label={`Gear ${m.gear}, ratio ${m.gearRatioLabel}, power efficiency ${m.engineEfficiencyPct} percent (${m.efficiencyLabel}), ${Math.round(m.clampedRpm)} RPM${m.isOptimalShift ? ', optimal shift point' : ''}`}
      onClick={(e) => {
        e.currentTarget.blur();
        setPinnedTooltip((prev) => !prev);
      }}
      onMouseLeave={() => setPinnedTooltip(false)}
      className={`group pointer-events-auto cursor-help relative flex flex-col items-center justify-between w-[38px] h-[66px] sm:w-[56px] sm:h-[104px] [@media(max-height:480px)]:w-[46px] [@media(max-height:480px)]:h-[80px] lg:w-[68px] lg:h-[132px] rounded-xl border px-1 sm:px-1.5 py-1 sm:py-2 transition-colors duration-150 shrink-0 select-none ${containerStyleClass}`}
    >
      {/* Hover / Tap Telemetry Tooltip */}
      <div
        data-testid="gear-telemetry-tooltip"
        role="tooltip"
        className={`pointer-events-none absolute bottom-[calc(100%+32px)] left-1/2 -translate-x-1/2 z-30 w-[168px] rounded-xl bg-slate-950/92 border border-white/25 shadow-[0_12px_30px_rgba(0,0,0,0.65)] hud-text-shadow px-2.5 py-2 text-[10px] transition-all duration-150 ${
          pinnedTooltip
            ? 'opacity-100 translate-y-0'
            : 'opacity-0 translate-y-1 group-hover:opacity-100 group-hover:translate-y-0'
        }`}
      >
        <div className="flex items-center justify-between gap-2 mb-1 whitespace-nowrap">
          <span className="uppercase tracking-wider text-slate-400">RATIO</span>
          <span className="font-mono font-bold text-slate-100 tabular-nums">
            {m.gearRatioLabel}
          </span>
        </div>
        <div className="flex items-center justify-between gap-2 mb-1 whitespace-nowrap">
          <span className="uppercase tracking-wider text-slate-400">PWR EFF</span>
          <span className={`font-mono font-bold tabular-nums ${effColorClass}`}>
            {m.engineEfficiencyPct}% · {m.efficiencyLabel}
          </span>
        </div>
        <div className="h-1 w-full rounded-full bg-white/10 overflow-hidden mb-1.5">
          <div
            className={`h-full transition-[width] duration-100 ${effBarColorClass}`}
            style={{ width: `${Math.max(4, m.engineEfficiencyPct)}%` }}
          />
        </div>
        <div className="flex items-center justify-between text-[9px] text-slate-400 font-mono tabular-nums">
          <span>{kmh} KM/H</span>
          <span>THR {throttleStateText}</span>
        </div>
      </div>

      {/* Kicker label */}
      <span className="text-[6.5px] sm:text-[8.5px] lg:text-[9px] font-bold uppercase tracking-[0.16em] sm:tracking-[0.18em] text-slate-400 leading-none">
        GEAR
      </span>

      {/* Primary Gear Readout */}
      <span
        data-testid="gear-indicator-value"
        className={`text-[24px] sm:text-[38px] [@media(max-height:480px)]:text-[28px] lg:text-[48px] font-bold leading-none tabular-nums transition-colors duration-100 ${gearNumeralColor}`}
        style={{ fontFamily: 'Chakra Petch, sans-serif' }}
      >
        {m.gear}
      </span>

      {/* Progressive RPM Shift Ladder + Prompt */}
      <div className="w-full flex flex-col items-center gap-0.5 sm:gap-1">
        <div
          className="w-full grid grid-cols-5 gap-[2px] px-0.5"
          aria-hidden="true"
        >
          {GEAR_RPM_SEGMENTS.map((threshold, idx) => {
            const active = m.clampedRpm >= threshold;
            const segColor = !active
              ? 'bg-slate-700/70'
              : idx >= 4
                ? 'bg-rose-400'
                : idx === 3
                  ? 'bg-amber-300'
                  : idx >= 2
                    ? 'bg-amber-400'
                    : 'bg-emerald-400';
            return (
              <span
                key={threshold}
                className={`h-[3px] sm:h-[3.5px] lg:h-[4px] rounded-[1px] transition-colors duration-75 ${segColor}`}
              />
            );
          })}
        </div>
        <span
          data-testid="gear-shift-prompt"
          className={`text-[6.5px] sm:text-[7.5px] lg:text-[8.5px] font-bold uppercase tracking-[0.14em] leading-none ${promptBadgeColor}`}
        >
          {m.promptLabel}
        </span>
      </div>
    </div>
  );
}
