import { useState } from 'react';
import {
  Activity,
  ArrowUp,
  Camera,
  CloudFog,
  CloudRain,
  CornerUpLeft,
  CornerUpRight,
  Flag,
  Flame,
  Gamepad2,
  Map as MapIcon,
  Maximize2,
  Megaphone,
  Minimize2,
  MoreHorizontal,
  Navigation,
  Pause,
  RotateCcw,
  SlidersHorizontal,
  Sun,
  Thermometer,
  Volume2,
  VolumeX,
  X,
} from 'lucide-react';
import {
  CBD_BUILDING_BLOCKS,
  CIRCUIT_CHECKPOINT_IDS,
  CIRCUIT_RACING_WAYPOINTS,
  FINISH_LINE,
  NAIROBI_LANDMARKS,
  NAIROBI_ROUNDABOUTS,
  NAIROBI_STREETS,
  PLAYER_SPAWN,
  getActiveCircuitLegRange,
  type NairobiLandmark,
} from '../game/nairobiMap';
import {
  NITRO_ACTIVE_DURATION,
  NITRO_COOLDOWN_DURATION,
  type PlayerInput,
} from '../game/physics';
import type { RelativeDirection } from '../game/rivals';
import { computeGearIndicatorMetrics } from '../game/speedometer';
import { getWeatherProfile, type WeatherCondition } from '../game/weather';
import { CircularSpeedometer } from './CircularSpeedometer';
import { GearIndicator } from './GearIndicator';
import type { CameraViewMode, GameMode, HudTelemetry } from './NairobiCanvas';

interface GameHudProps {
  telemetry: HudTelemetry | null;
  mode: GameMode;
  isFinishing?: boolean;
  cameraMode: CameraViewMode;
  weather: WeatherCondition;
  muted: boolean;
  showTouchControls: boolean;
  showPerfCounter: boolean;
  autoDrive: boolean;
  arrivalBanner: NairobiLandmark | null;
  onCycleCamera: () => void;
  onCycleWeather: () => void;
  onToggleTouchControls: () => void;
  onTogglePerfCounter: () => void;
  onOpenSettings: () => void;
  onRecoverRoad: () => void;
  onToggleGuide: () => void;
  onToggleMute: () => void;
  onTogglePause: () => void;
  onHonkHorn: () => void;
  onNextLandmark: () => void;
  onTriggerNitrous: () => void;
  onVirtualControl: (key: keyof PlayerInput, active: boolean) => void;
}

function formatTimer(seconds: number): string {
  const mins = Math.floor(seconds / 60);
  const secs = Math.floor(seconds % 60);
  const tenths = Math.floor((seconds * 10) % 10);
  return `${String(mins).padStart(2, '0')}:${String(secs).padStart(2, '0')}.${tenths}`;
}

function ordinal(n: number): string {
  if (n === 1) return '1ST';
  if (n === 2) return '2ND';
  if (n === 3) return '3RD';
  return `${n}TH`;
}

export function GameHud({
  telemetry,
  mode,
  isFinishing = false,
  cameraMode,
  weather,
  muted,
  showTouchControls,
  showPerfCounter,
  autoDrive,
  arrivalBanner,
  onCycleCamera,
  onCycleWeather,
  onToggleTouchControls,
  onTogglePerfCounter,
  onOpenSettings,
  onRecoverRoad,
  onToggleGuide,
  onToggleMute,
  onTogglePause,
  onHonkHorn,
  onNextLandmark,
  onTriggerNitrous,
  onVirtualControl,
}: GameHudProps) {
  const [minimapExpanded, setMinimapExpanded] = useState(false);
  const [mobileToolsOpen, setMobileToolsOpen] = useState(false);

  const weatherProfile = getWeatherProfile(weather);
  const gripPercent = Math.round(weatherProfile.gripMultiplier * 100);
  const guidance = telemetry?.guidance;
  const distRounded = guidance ? Math.round(guidance.distanceMeters) : 0;
  const bearingDeg = guidance ? Math.round((guidance.bearingDeltaRad * 180) / Math.PI) : 0;
  const kmh = telemetry ? telemetry.kmh : 0;
  const rpm = telemetry ? telemetry.rpm : 950;
  const nitroPct = telemetry ? Math.round(telemetry.nitro) : 100;
  const nitroPhase = telemetry?.nitroPhase ?? 'ready';
  const nitroTimer = telemetry?.nitroTimer ?? 0;
  const nitroProgressPct =
    nitroPhase === 'active'
      ? Math.max(0, Math.min(100, Math.round((nitroTimer / NITRO_ACTIVE_DURATION) * 100)))
      : nitroPhase === 'cooldown'
        ? Math.max(0, Math.min(100, Math.round((1 - nitroTimer / NITRO_COOLDOWN_DURATION) * 100)))
        : 100;
  const onFinalSprint = Boolean(telemetry?.onFinalSprint);
  const engineTemp = telemetry ? Math.round(telemetry.engineTemp) : 12;
  const engineTempCelsius = Math.round(65 + engineTemp * 0.6);
  const engineTempState =
    engineTemp >= 88 ? 'PEAK HEAT' : engineTemp >= 68 ? 'HOT' : engineTemp >= 40 ? 'WARM' : 'COOL';
  const countdown = telemetry?.countdownStage ?? -1;

  const circuitRoutePoints = CIRCUIT_RACING_WAYPOINTS.map((wp) => `${wp.x},${wp.z}`).join(' ');
  const activeLegRange = getActiveCircuitLegRange(telemetry?.checkpointIndex ?? 0);
  const activeLegWaypoints =
    activeLegRange.startIdx === 0
      ? [PLAYER_SPAWN, ...CIRCUIT_RACING_WAYPOINTS.slice(0, activeLegRange.endIdx + 1)]
      : CIRCUIT_RACING_WAYPOINTS.slice(activeLegRange.startIdx, activeLegRange.endIdx + 1);
  const activeLegPoints = activeLegWaypoints.map((wp) => `${wp.x},${wp.z}`).join(' ');
  const gpsTargetPoint =
    mode === 'circuit' && telemetry?.circuitTurnHint?.targetPoint
      ? telemetry.circuitTurnHint.targetPoint
      : guidance
        ? { x: guidance.targetLandmark.waypointX, z: guidance.targetLandmark.waypointZ }
        : null;

  const rivalTrackers = telemetry?.rivalTrackers ?? [];
  const leftWingRival = rivalTrackers.find(
    (r) => r.directionLabel === 'LEFT' && r.distanceMeters >= 28,
  );
  const rightWingRival = rivalTrackers.find(
    (r) => r.directionLabel === 'RIGHT' && r.distanceMeters >= 28,
  );
  const activeTurnDir: RelativeDirection =
    telemetry?.circuitTurnHint?.direction ??
    (bearingDeg > 30 ? 'RIGHT' : bearingDeg < -30 ? 'LEFT' : Math.abs(bearingDeg) > 140 ? 'BEHIND' : 'AHEAD');
  const isWrongWay = Boolean(
    !isFinishing &&
      (telemetry?.circuitTurnHint?.isWrongWay || (mode === 'free' && Math.abs(bearingDeg) > 135)),
  );
  const isOffRoute = Boolean(
    !isFinishing && !isWrongWay && telemetry?.circuitTurnHint?.isOffRoute,
  );
  const turnActionLabel = isFinishing
    ? 'CHECKERED FLAG · STOPPING'
    : isWrongWay
      ? 'WRONG WAY · U-TURN'
      : isOffRoute
        ? 'OFF ROUTE · REJOIN'
        : activeTurnDir === 'RIGHT'
          ? 'TURN RIGHT'
          : activeTurnDir === 'LEFT'
            ? 'TURN LEFT'
            : activeTurnDir === 'BEHIND'
              ? 'U-TURN'
              : 'STRAIGHT';
  const activeTurnStreet =
    telemetry?.circuitTurnHint?.streetName ?? guidance?.nextTurnStreet ?? 'Kenyatta Avenue';
  const activeTurnDist =
    telemetry?.circuitTurnHint?.distanceMeters ?? Math.round(guidance?.distToTurnMeters ?? distRounded);

  const activeInputs = telemetry?.activeInputs;
  const isThrottleActive = Boolean(
    activeInputs?.throttle || (autoDrive && !activeInputs?.brake && kmh > 0),
  );
  const isBrakingActive = Boolean(activeInputs?.brake);
  const gearMetrics = computeGearIndicatorMetrics({
    kmh,
    rpm: telemetry?.rpm,
    telemetryGear: telemetry?.gear,
    isBoosting: Boolean(telemetry?.isBoosting),
    throttle: isThrottleActive,
    isBraking: isBrakingActive,
  });
  const countdownProgress = telemetry?.countdownProgress ?? 1;
  const countdownScale =
    countdown >= 0 ? 1 + (countdown === 0 ? 0.14 : Math.max(0, countdownProgress - 0.5) * 0.45) : 1;

  const bindPad = (key: keyof PlayerInput) => ({
    onPointerDown: (e: React.PointerEvent<HTMLButtonElement>) => {
      e.preventDefault();
      e.currentTarget.setPointerCapture(e.pointerId);
      onVirtualControl(key, true);
    },
    onPointerUp: () => onVirtualControl(key, false),
    onPointerCancel: () => onVirtualControl(key, false),
  });

  return (
    <div className="fixed inset-0 z-10 pointer-events-none overflow-hidden p-2 sm:p-3.5 md:p-5 pb-[max(0.5rem,env(safe-area-inset-bottom))] flex flex-col justify-between">
      {/* Top Row: Minimap Overlay (Left) | Race Telemetry & Direction Strip (Center, wraps cleanly below on <lg) | Utility Buttons (Right) */}
      <div className="flex flex-wrap lg:flex-nowrap items-start justify-between gap-1.5 sm:gap-3">
        {/* Top-Left: Enhanced City Layout & Upcoming Checkpoints Minimap Overlay + Turn-by-Turn GPS */}
        <div
          className={`order-1 flex items-start gap-1.5 sm:gap-2.5 pointer-events-auto min-w-0 lg:shrink-0 ${
            minimapExpanded ? 'flex-col' : 'flex-row'
          }`}
        >
          <div
            data-testid="minimap-overlay"
            className={`rounded-xl hud-glass p-1 sm:p-1.5 shrink-0 flex flex-col transition-all duration-150 ${
              minimapExpanded
                ? 'w-52 h-60 sm:w-60 sm:h-68 md:w-68 md:h-76'
                : 'w-20 h-22 sm:w-32 sm:h-36 md:w-40 md:h-44 [@media(max-height:480px)]:w-22 [@media(max-height:480px)]:h-22'
            }`}
          >
            <div className="flex items-center justify-between gap-1 px-1 pb-1">
              <span className="text-[9px] font-bold uppercase tracking-widest text-cyan-300 truncate hud-text-shadow">
                {mode === 'circuit'
                  ? onFinalSprint
                    ? 'NAIROBI MAP · 🏁 FINISH'
                    : `NAIROBI MAP · CP ${Math.min((telemetry?.checkpointIndex ?? 0) + 1, telemetry?.totalCheckpoints ?? 6)}/${telemetry?.totalCheckpoints ?? 6}`
                  : 'NAIROBI CITY MAP'}
              </span>
              <button
                type="button"
                tabIndex={-1}
                data-testid="minimap-expand-btn"
                aria-label={minimapExpanded ? 'Shrink minimap' : 'Expand minimap'}
                title={minimapExpanded ? 'Compact Minimap' : 'Expand Minimap'}
                onClick={(e) => {
                  e.currentTarget.blur();
                  setMinimapExpanded((prev) => !prev);
                }}
                className="w-5 h-5 rounded bg-white/15 hover:bg-white/25 text-slate-100 flex items-center justify-center cursor-pointer shrink-0"
              >
                {minimapExpanded ? (
                  <Minimize2 className="w-3 h-3" />
                ) : (
                  <Maximize2 className="w-3 h-3" />
                )}
              </button>
            </div>

            <svg
              viewBox="-375 -395 750 845"
              className="w-full flex-1 rounded-lg overflow-hidden"
              role="img"
              aria-label="Nairobi CBD live GPS minimap"
            >
              {/* Translucent Glass City Base & Parks */}
              <rect x="-375" y="-395" width="750" height="845" rx="16" fill="rgba(10, 16, 24, 0.34)" />
              <rect x="-365" y="-230" width="180" height="420" rx="12" fill="#163526" fillOpacity="0.48" />
              <ellipse cx="-268" cy="38" rx="36" ry="62" fill="#0f3a52" fillOpacity="0.55" />

              {/* CBD City Building Block Silhouettes */}
              {CBD_BUILDING_BLOCKS.map((blk) => (
                <rect
                  key={blk.id}
                  x={blk.x - blk.halfW}
                  y={blk.z - blk.halfD}
                  width={blk.halfW * 2}
                  height={blk.halfD * 2}
                  rx="4"
                  fill="#1e293b"
                  fillOpacity="0.46"
                  stroke="#475569"
                  strokeOpacity="0.55"
                  strokeWidth="2"
                />
              ))}

              {/* Street Corridors */}
              {NAIROBI_STREETS.map((s) =>
                s.axis === 'ns' ? (
                  <line
                    key={s.id}
                    x1={s.coord}
                    y1={s.start}
                    x2={s.coord}
                    y2={s.end}
                    stroke="#64748b"
                    strokeOpacity="0.58"
                    strokeWidth={s.width * 0.72}
                    strokeLinecap="round"
                  />
                ) : (
                  <line
                    key={s.id}
                    x1={s.start}
                    y1={s.coord}
                    x2={s.end}
                    y2={s.coord}
                    stroke="#64748b"
                    strokeOpacity="0.58"
                    strokeWidth={s.width * 0.72}
                    strokeLinecap="round"
                  />
                ),
              )}

              {/* Full Circuit Reference Outline + Highlighted Active Leg Route */}
              {mode === 'circuit' && (
                <>
                  <polyline
                    points={circuitRoutePoints}
                    fill="none"
                    stroke="#38bdf8"
                    strokeOpacity="0.26"
                    strokeWidth="5"
                    strokeDasharray="10 8"
                    strokeLinejoin="round"
                  />
                  <polyline
                    data-testid="minimap-active-leg"
                    points={activeLegPoints}
                    fill="none"
                    stroke={onFinalSprint ? '#facc15' : '#10b981'}
                    strokeOpacity="0.92"
                    strokeWidth="8"
                    strokeDasharray="14 8"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  />
                </>
              )}

              {/* Nairobi Expressway Viaduct Corridor */}
              <polyline
                points="-192,-384 -192,387 320,387"
                fill="none"
                stroke="#f59e0b"
                strokeOpacity="0.34"
                strokeWidth="5"
                strokeDasharray="12 8"
              />

              {/* Roundabouts */}
              {NAIROBI_ROUNDABOUTS.map((rb) => (
                <circle
                  key={rb.id}
                  cx={rb.x}
                  cy={rb.z}
                  r={rb.outerRadius * 0.72}
                  fill="#3b495e"
                  stroke="#64748b"
                  strokeWidth="2.6"
                />
              ))}

              {/* Compact City Street Name Anchors when expanded */}
              {minimapExpanded && (
                <g fontSize="19" fontWeight="700" fill="#94a3b8" textAnchor="middle">
                  <text x="-152" y="-175" transform="rotate(-90 -152 -175)">UHURU HWY</text>
                  <text x="-24" y="-66">KENYATTA AVE</text>
                  <text x="88" y="102" transform="rotate(-90 88 102)">MOI AVE</text>
                  <text x="15" y="190">HAILE SELASSIE</text>
                </g>
              )}

              {/* Ordered Circuit Checkpoints (Cleared / Active / Upcoming) */}
              {mode === 'circuit' ? (
                CIRCUIT_CHECKPOINT_IDS.map((cpId, idx) => {
                  const lm = NAIROBI_LANDMARKS.find((l) => l.id === cpId);
                  if (!lm) return null;
                  const curIdx = telemetry?.checkpointIndex ?? 0;
                  const isCleared = idx < curIdx;
                  const isActive = idx === curIdx;
                  return (
                    <g
                      key={cpId}
                      data-testid={isActive ? 'minimap-active-checkpoint' : 'minimap-upcoming-checkpoint'}
                      transform={`translate(${lm.waypointX}, ${lm.waypointZ})`}
                    >
                      {isActive && (
                        <circle
                          r="30"
                          fill="#f59e0b"
                          fillOpacity="0.28"
                          stroke="#facc15"
                          strokeWidth="3"
                        />
                      )}
                      <circle
                        r={isActive ? 19 : 14.5}
                        fill={isCleared ? '#065f46' : isActive ? '#f59e0b' : '#0f172a'}
                        stroke={isCleared ? '#34d399' : isActive ? '#ffffff' : '#38bdf8'}
                        strokeWidth="3.2"
                      />
                      <text
                        textAnchor="middle"
                        dominantBaseline="central"
                        fontSize="17"
                        fontWeight="800"
                        fill={isActive ? '#0f172a' : isCleared ? '#6ee7b7' : '#e0f2fe'}
                      >
                        {isCleared ? '✓' : idx + 1}
                      </text>
                    </g>
                  );
                })
              ) : (
                NAIROBI_LANDMARKS.map((lm) => {
                  const isTarget = guidance?.targetLandmark.id === lm.id;
                  return (
                    <g
                      key={lm.id}
                      transform={`translate(${lm.waypointX}, ${lm.waypointZ})`}
                    >
                      {isTarget && <circle r="26" fill="#f59e0b" fillOpacity="0.28" />}
                      <circle
                        r={isTarget ? 15 : 8.5}
                        fill={isTarget ? '#f59e0b' : '#38bdf8'}
                        stroke="#0f172a"
                        strokeWidth="2.8"
                      />
                    </g>
                  );
                })
              )}

              {/* Dedicated Checkered Finish Line Marker (Circuit Race Mode) */}
              {mode === 'circuit' && (
                <g
                  data-testid="minimap-finish-marker"
                  transform={`translate(${FINISH_LINE.x}, ${FINISH_LINE.z})`}
                >
                  {onFinalSprint && (
                    <circle
                      r="34"
                      fill="#10b981"
                      fillOpacity="0.3"
                      stroke="#facc15"
                      strokeWidth="3.6"
                    />
                  )}
                  <rect
                    x="-16"
                    y="-10"
                    width="32"
                    height="20"
                    rx="4"
                    fill="#0f172a"
                    stroke={onFinalSprint ? '#34d399' : '#facc15'}
                    strokeWidth="3"
                  />
                  {/* Mini checkered squares */}
                  <rect x="-12" y="-6.5" width="6" height="6.5" fill="#ffffff" />
                  <rect x="0" y="-6.5" width="6" height="6.5" fill="#ffffff" />
                  <rect x="-6" y="0" width="6" height="6.5" fill="#ffffff" />
                  <rect x="6" y="0" width="6" height="6.5" fill="#ffffff" />
                </g>
              )}

              {/* Traffic dots */}
              {telemetry?.trafficPositions.map((t, i) => (
                <circle
                  key={`t-${i}`}
                  cx={t.x}
                  cy={t.z}
                  r={t.archetype === 'matatu' ? 6 : 4.5}
                  fill={t.archetype === 'matatu' ? '#facc15' : '#64748b'}
                />
              ))}

              {/* AI Rival Racers */}
              {telemetry?.rivalPositions.map((r, i) => (
                <g key={`r-${i}`}>
                  {i === 0 && (
                    <circle cx={r.x} cy={r.z} r="16" fill="none" stroke="#facc15" strokeWidth="2.6" />
                  )}
                  <circle
                    cx={r.x}
                    cy={r.z}
                    r="10"
                    fill={r.color}
                    stroke="#ffffff"
                    strokeWidth="2.8"
                  />
                </g>
              ))}

              {/* Best-Lap Ghost Vehicle Marker */}
              {telemetry?.ghostPosition && (
                <g
                  data-testid="minimap-ghost-marker"
                  transform={`translate(${telemetry.ghostPosition.x}, ${telemetry.ghostPosition.z}) rotate(${
                    (telemetry.ghostPosition.heading * 180) / Math.PI
                  })`}
                >
                  <circle
                    r="20"
                    fill="#38bdf8"
                    fillOpacity="0.18"
                    stroke="#7dd3fc"
                    strokeWidth="2.2"
                    strokeDasharray="5 4"
                  />
                  <polygon
                    points="0,-19 13,13 0,6 -13,13"
                    fill="#38bdf8"
                    fillOpacity="0.72"
                    stroke="#e0f2fe"
                    strokeWidth="2.6"
                  />
                </g>
              )}

              {/* Active GPS Guidance Line from Player to Immediate Street Waypoint / Target */}
              {telemetry && gpsTargetPoint && (
                <line
                  x1={telemetry.x}
                  y1={telemetry.z}
                  x2={gpsTargetPoint.x}
                  y2={gpsTargetPoint.z}
                  stroke="#f59e0b"
                  strokeWidth="5"
                  strokeDasharray="10 7"
                  strokeOpacity="0.86"
                />
              )}

              {/* Player Vehicle Arrow & Forward Cone */}
              {telemetry && (
                <g
                  data-testid="minimap-player-marker"
                  transform={`translate(${telemetry.x}, ${telemetry.z}) rotate(${
                    (telemetry.heading * 180) / Math.PI
                  })`}
                >
                  <polygon
                    points="0,-48 21,-12 -21,-12"
                    fill="#10b981"
                    fillOpacity="0.22"
                  />
                  <polygon
                    points="0,-24 16,16 0,8 -16,16"
                    fill="#10b981"
                    stroke="#ffffff"
                    strokeWidth="3.8"
                  />
                </g>
              )}
            </svg>
          </div>

          <div className="hud-glass hud-text-shadow rounded-xl px-2 py-1 sm:px-3 sm:py-2 [@media(max-height:480px)]:py-1 w-[132px] sm:w-[205px] lg:w-[215px] shrink-0">
            <div className="flex items-center justify-between gap-1.5 mb-0.5 sm:mb-1">
              <span className="text-[10px] sm:text-[11px] font-semibold uppercase tracking-wider text-emerald-400 truncate">
                {guidance?.currentStreet ?? 'Kenyatta Avenue'}
              </span>
              <span className="font-mono text-[11px] sm:text-xs text-slate-100 tabular-nums shrink-0">
                {distRounded} m
              </span>
            </div>

            <div className="flex items-center gap-2">
              <div className="w-7 h-7 sm:w-8 sm:h-8 rounded-lg bg-amber-500/20 border border-amber-400/45 flex items-center justify-center shrink-0">
                <svg
                  viewBox="0 0 24 24"
                  className="w-4 h-4 sm:w-5 sm:h-5 text-amber-300"
                  style={{ transform: `rotate(${bearingDeg}deg)` }}
                >
                  <path fill="currentColor" d="M12 2L4.5 20.3l.7.7L12 18l6.8 3 .7-.7z" />
                </svg>
              </div>
              <div className="min-w-0">
                <div className="text-xs sm:text-sm font-bold text-white truncate">
                  {guidance?.targetLandmark.shortName ?? 'KICC Tower'}
                </div>
                <div className="text-[11px] sm:text-xs text-slate-200 truncate">
                  {guidance?.instruction ?? 'Drive East on Kenyatta Ave'}
                </div>
              </div>
            </div>

            <div className="mt-1 sm:mt-2 pt-1 sm:pt-1.5 border-t border-white/15 flex items-center justify-between gap-1.5 text-[10px] sm:text-[11px] text-slate-300">
              <span className="truncate">{guidance?.targetLandmark.street}</span>
              <button
                type="button"
                tabIndex={-1}
                onClick={(e) => {
                  e.currentTarget.blur();
                  onNextLandmark();
                }}
                className="text-amber-300 hover:text-amber-200 font-semibold whitespace-nowrap cursor-pointer"
              >
                Next [N]
              </button>
            </div>
          </div>
        </div>

        {/* Center-Top: Motorsport Position / Split / Combo Cluster (lg+) + Direction Identifiers (All Viewports) */}
        <div className="order-3 lg:order-2 basis-full lg:basis-auto min-w-0 flex flex-col items-center gap-1.5 sm:gap-2">
          <div className="hidden lg:flex hud-glass hud-text-shadow rounded-xl px-5 py-2 items-center gap-5">
            {mode === 'circuit' && (
              <>
                <div className="text-center">
                  <div className="text-[10px] uppercase tracking-widest text-slate-200">POS</div>
                  <div
                    className="text-2xl font-bold text-amber-400 leading-none tabular-nums"
                    style={{ fontFamily: 'Chakra Petch, sans-serif' }}
                  >
                    {ordinal(telemetry?.racePosition ?? 1)}
                    <span className="text-sm text-slate-200 font-normal">/{telemetry?.totalRacers ?? 5}</span>
                  </div>
                </div>
                <div className="h-7 w-px bg-white/15" />
              </>
            )}

            <div className="text-center">
              <div className="text-[10px] uppercase tracking-widest text-slate-200">
                {mode === 'circuit' ? (onFinalSprint ? 'FINAL SPRINT' : 'CHECKPOINT') : 'LANDMARK'}
              </div>
              <div
                className={`text-xl font-bold leading-none tabular-nums ${
                  onFinalSprint ? 'text-emerald-300' : 'text-white'
                }`}
                style={{ fontFamily: 'Chakra Petch, sans-serif' }}
              >
                {mode === 'circuit'
                  ? onFinalSprint
                    ? '6/6 → 🏁'
                    : `${telemetry?.checkpointIndex ?? 0}/${telemetry?.totalCheckpoints ?? 6}`
                  : `${NAIROBI_LANDMARKS.length} SITES`}
              </div>
            </div>

            <div className="h-7 w-px bg-white/15" />

            <div className="text-center">
              <div className="text-[10px] uppercase tracking-widest text-slate-200">TIME</div>
              <div
                className="text-xl font-bold text-emerald-300 leading-none font-mono tabular-nums"
                style={{ fontFamily: 'JetBrains Mono, monospace' }}
              >
                {formatTimer(telemetry?.elapsedTime ?? 0)}
              </div>
            </div>

            {(telemetry?.totalDriftScore ?? 0) + (telemetry?.driftScoreActive ?? 0) > 0 && (
              <>
                <div className="h-7 w-px bg-white/15" />
                <div className="text-center">
                  <div className="text-[10px] uppercase tracking-widest text-slate-200">STYLE PTS</div>
                  <div
                    className="text-xl font-bold text-sky-400 leading-none tabular-nums"
                    style={{ fontFamily: 'Chakra Petch, sans-serif' }}
                  >
                    {Math.round((telemetry?.totalDriftScore ?? 0) + (telemetry?.driftScoreActive ?? 0))}
                  </div>
                </div>
              </>
            )}

            {mode === 'circuit' && telemetry?.ghostLapTime != null && (
              <>
                <div className="h-7 w-px bg-white/15" />
                <div data-testid="hud-ghost-badge" className="text-center">
                  <div className="text-[10px] uppercase tracking-widest text-cyan-200">GHOST</div>
                  <div
                    className="text-base font-bold text-cyan-200 leading-none font-mono tabular-nums"
                    style={{ fontFamily: 'JetBrains Mono, monospace' }}
                  >
                    {formatTimer(telemetry.ghostLapTime)}
                  </div>
                </div>
              </>
            )}

            <div className="h-7 w-px bg-white/15" />
            <div data-testid="weather-status-badge" className="text-center">
              <div className="text-[10px] uppercase tracking-widest text-slate-200">
                {weatherProfile.shortLabel}
              </div>
              <div
                className={`text-xs font-bold leading-tight whitespace-nowrap ${
                  weather === 'rainy'
                    ? 'text-sky-300'
                    : weather === 'foggy'
                      ? 'text-slate-100'
                      : 'text-amber-300'
                }`}
              >
                {gripPercent}% GRIP · {weatherProfile.visibilityMeters}m
              </div>
            </div>
          </div>

          {/* Direction Identifier Bar: Next Turn / Off-Route / Wrong-Way / Finish Line + Rival Pack */}
          <div
            data-testid="direction-identifier-bar"
            className={`hud-text-shadow rounded-xl px-2 sm:px-3 py-1 sm:py-1.5 [@media(max-height:480px)]:py-0.5 flex items-center gap-1.5 sm:gap-2.5 flex-wrap justify-center max-w-[96vw] lg:max-w-[540px] ${
              isWrongWay
                ? 'border bg-rose-950/60 border-rose-400/75 text-rose-100 shadow-lg'
                : isFinishing || onFinalSprint
                  ? 'border bg-emerald-950/60 border-emerald-400/70 text-emerald-100 shadow-lg'
                  : isOffRoute
                    ? 'border bg-amber-950/60 border-amber-400/75 text-amber-100 shadow-lg'
                    : 'hud-glass-subtle'
            }`}
          >
            <div
              className={`flex items-center gap-1 sm:gap-1.5 text-[10px] sm:text-[11px] font-bold whitespace-nowrap ${
                isWrongWay
                  ? 'text-rose-200'
                  : isFinishing || onFinalSprint
                    ? 'text-emerald-300'
                    : isOffRoute
                      ? 'text-amber-300'
                      : 'text-cyan-300'
              }`}
            >
              {(isFinishing || onFinalSprint) && !isWrongWay ? (
                <Flag className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
              ) : activeTurnDir === 'RIGHT' && !isWrongWay ? (
                <CornerUpRight className="w-3.5 h-3.5 text-amber-400 shrink-0" />
              ) : activeTurnDir === 'LEFT' && !isWrongWay ? (
                <CornerUpLeft className="w-3.5 h-3.5 text-amber-400 shrink-0" />
              ) : isWrongWay || activeTurnDir === 'BEHIND' ? (
                <RotateCcw className="w-3.5 h-3.5 text-rose-400 shrink-0" />
              ) : (
                <ArrowUp className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
              )}
              <span className="uppercase tracking-wider">
                {isFinishing
                  ? 'CHECKERED FLAG · STOPPING'
                  : `${turnActionLabel}: ${activeTurnStreet
                      .replace(' Roundabout', ' Rdbt')
                      .replace(' Avenue', ' Ave')}`}
              </span>
              {!isFinishing && (
                <span className="font-mono text-[10px] sm:text-[11px] text-slate-100 tabular-nums">
                  ({activeTurnDist}m)
                </span>
              )}
            </div>

            {mode === 'circuit' && rivalTrackers.length > 0 && (
              <>
                <div className="h-3.5 w-px bg-white/20 hidden sm:block" />
                <div className="flex items-center gap-1 sm:gap-1.5 whitespace-nowrap">
                  <span className="text-[9px] sm:text-[10px] font-bold uppercase tracking-widest text-slate-200">
                    PACK
                  </span>
                  {rivalTrackers.slice(0, 2).map((rt) => (
                    <div
                      key={rt.id}
                      data-testid="rival-direction-pill"
                      className="flex items-center gap-1 px-1.5 sm:px-2 py-0.5 rounded-md bg-slate-950/40 border border-white/20 text-[10px] sm:text-[11px] whitespace-nowrap"
                    >
                      <span
                        className="w-2 h-2 rounded-full shrink-0"
                        style={{ backgroundColor: rt.color }}
                      />
                      <Navigation
                        className="w-3 h-3 text-amber-400 shrink-0 transition-transform duration-100"
                        style={{ transform: `rotate(${Math.round((rt.bearingDeltaRad * 180) / Math.PI)}deg)` }}
                      />
                      <span className="font-semibold text-slate-100">{rt.shortName}</span>
                      <span className="font-mono text-[10px] text-amber-300 tabular-nums">
                        {rt.distanceMeters}m
                      </span>
                      <span className="text-[10px] text-slate-400 hidden xl:inline">
                        · {rt.streetName
                          .replace(' Highway (A104)', ' Hwy')
                          .replace(' Avenue', ' Ave')
                          .replace(' Street', ' St')
                          .replace(' Roundabout', ' Rdbt')}
                      </span>
                    </div>
                  ))}
                </div>
              </>
            )}
          </div>

          {/* Single Priority Event Toast/Warning (prevents multi-banner stacking over the driving road horizon) */}
          {isFinishing ? (
            <div
              data-testid="finish-stopping-banner"
              className="hud-glass hud-text-shadow !border-emerald-400/75 rounded-xl px-4 py-1.5 max-w-sm text-center"
            >
              <div className="text-[10px] font-bold uppercase tracking-widest text-emerald-300">
                Finish Line Crossed · Race Complete
              </div>
              <div className="text-sm sm:text-base font-bold text-white">
                Braking to a Clean Stop ({kmh} km/h)
              </div>
            </div>
          ) : telemetry?.obstacleAlert && countdown < 0 ? (
            <div
              data-testid="obstacle-avoid-alert"
              className={`px-3 py-1 rounded-lg border font-bold text-[11px] sm:text-xs tracking-wider uppercase shadow-lg flex items-center gap-2 ${
                telemetry.obstacleAlert.severity === 'critical'
                  ? 'bg-rose-600/75 border-rose-300/70 text-white'
                  : 'bg-amber-500/80 border-amber-200/80 text-slate-950'
              }`}
            >
              <span>
                {telemetry.obstacleAlert.avoidSide === 'LEFT'
                  ? '◀ DODGE LEFT'
                  : 'DODGE RIGHT ▶'}
              </span>
              <span className="opacity-80">·</span>
              <span>
                {telemetry.obstacleAlert.label} ({telemetry.obstacleAlert.distanceMeters}m)
              </span>
            </div>
          ) : arrivalBanner ? (
            <div className="hud-glass hud-text-shadow !border-emerald-400/55 rounded-xl px-4 py-1.5 max-w-sm text-center">
              <div className="text-[10px] font-semibold uppercase tracking-wider text-emerald-400">
                Checkpoint Cleared · {arrivalBanner.district}
              </div>
              <div className="text-sm sm:text-base font-bold text-white">{arrivalBanner.name}</div>
            </div>
          ) : telemetry && telemetry.nearMissPopupTimer > 0 ? (
            <div className="px-3.5 py-0.5 sm:py-1 rounded-md bg-sky-400/80 border border-sky-200/75 text-slate-950 font-bold text-[11px] sm:text-xs tracking-wider uppercase shadow-lg">
              NEAR MISS! +150 PTS · +NITRO
            </div>
          ) : telemetry && telemetry.obstacleEvadedTimer > 0 ? (
            <div
              data-testid="obstacle-evaded-toast"
              className="px-3.5 py-0.5 sm:py-1 rounded-md bg-emerald-400/80 border border-emerald-200/75 text-slate-950 font-bold text-[11px] sm:text-xs tracking-wider uppercase shadow-lg"
            >
              CLEAN DODGE +100 PTS
            </div>
          ) : telemetry && telemetry.driftScoreActive > 15 ? (
            <div className="px-3.5 py-0.5 sm:py-1 rounded-md bg-amber-500/80 border border-amber-200/75 text-slate-950 font-bold text-[11px] sm:text-xs tracking-wider uppercase shadow-lg">
              POWER SLIDE +{Math.round(telemetry.driftScoreActive)}
            </div>
          ) : null}
        </div>

        {/* Top-Right Utility Controls (compact primary bar + expandable tools drawer on narrow mobile so center horizon stays completely clear) */}
        <div className="order-2 lg:order-3 relative z-20 flex flex-col items-end gap-1 pointer-events-auto shrink-0">
          <div className="relative flex flex-wrap justify-end items-center gap-1 sm:gap-1.5 max-w-[116px] sm:max-w-[240px] lg:max-w-[340px] 2xl:max-w-none">
            <button
              type="button"
              tabIndex={-1}
              data-testid="weather-toggle-btn"
              aria-label={`Weather condition: ${weatherProfile.label}. Click to switch`}
              title={`Weather: ${weatherProfile.label} [T]`}
              onClick={(e) => {
                e.currentTarget.blur();
                onCycleWeather();
              }}
              className={`h-8 lg:h-9 px-2 lg:px-2.5 rounded-lg border flex items-center gap-1.5 text-xs font-semibold cursor-pointer whitespace-nowrap transition-colors hud-glass-btn hud-text-shadow ${
                weather === 'rainy'
                  ? 'border-sky-400/70 text-sky-300'
                  : weather === 'foggy'
                    ? 'border-slate-300/70 text-slate-100'
                    : 'border-white/25 text-amber-300'
              }`}
            >
              {weather === 'rainy' ? (
                <CloudRain className="w-3.5 h-3.5 text-sky-300 shrink-0" />
              ) : weather === 'foggy' ? (
                <CloudFog className="w-3.5 h-3.5 text-slate-200 shrink-0" />
              ) : (
                <Sun className="w-3.5 h-3.5 text-amber-400 shrink-0" />
              )}
              <span className="hidden sm:inline">{weatherProfile.shortLabel}</span>
              <span className="hidden xl:inline text-[10px] opacity-75">[T]</span>
            </button>

            <button
              type="button"
              tabIndex={-1}
              aria-label={`Camera mode (${cameraMode})`}
              title={`Camera: ${cameraMode} [C]`}
              onClick={(e) => {
                e.currentTarget.blur();
                onCycleCamera();
              }}
              className="h-8 lg:h-9 px-2 lg:px-2.5 rounded-lg border hud-glass-btn hud-text-shadow text-slate-100 flex items-center gap-1.5 text-xs font-semibold cursor-pointer whitespace-nowrap"
            >
              <Camera className="w-3.5 h-3.5 text-sky-400 shrink-0" />
              <span className="hidden lg:inline capitalize">{cameraMode}</span>
            </button>

            <button
              type="button"
              tabIndex={-1}
              aria-label="Open controls and sensitivity settings"
              title="Controls & Sensitivity [O]"
              data-testid="hud-settings-btn"
              onClick={(e) => {
                e.currentTarget.blur();
                onOpenSettings();
              }}
              className="hidden sm:flex h-8 lg:h-9 px-2 lg:px-2.5 rounded-lg border hud-glass-btn hud-text-shadow text-slate-100 items-center gap-1.5 text-xs font-semibold cursor-pointer whitespace-nowrap"
            >
              <SlidersHorizontal className="w-3.5 h-3.5 text-amber-400 shrink-0" />
              <span className="hidden xl:inline">Sensitivity [O]</span>
            </button>

            <button
              type="button"
              tabIndex={-1}
              aria-label="Toggle on-screen pedals"
              title="On-Screen Racing Controls [V]"
              onClick={(e) => {
                e.currentTarget.blur();
                onToggleTouchControls();
              }}
              className={`hidden sm:flex w-8 h-8 lg:w-9 lg:h-9 rounded-lg border items-center justify-center cursor-pointer shrink-0 ${
                showTouchControls
                  ? 'bg-amber-500/85 text-slate-950 border-amber-300'
                  : 'hud-glass-btn text-slate-100'
              }`}
            >
              <Gamepad2 className="w-4 h-4" />
            </button>

            <button
              type="button"
              tabIndex={-1}
              aria-label="Reset car to road"
              title="Track Recovery [R]"
              onClick={(e) => {
                e.currentTarget.blur();
                onRecoverRoad();
              }}
              className="w-8 h-8 lg:w-9 lg:h-9 rounded-lg border hud-glass-btn text-slate-100 flex items-center justify-center cursor-pointer shrink-0"
            >
              <RotateCcw className="w-3.5 h-3.5 text-amber-400" />
            </button>

            <button
              type="button"
              tabIndex={-1}
              aria-label="Open Nairobi Map & Guide"
              title="Nairobi Map & AI Guide [G]"
              onClick={(e) => {
                e.currentTarget.blur();
                onToggleGuide();
              }}
              className="h-8 lg:h-9 px-2 lg:px-2.5 rounded-lg border hud-glass-btn hud-text-shadow text-slate-100 flex items-center gap-1.5 text-xs font-semibold cursor-pointer whitespace-nowrap"
            >
              <MapIcon className="w-3.5 h-3.5 text-emerald-400 shrink-0" />
              <span className="hidden lg:inline">City Map [G]</span>
            </button>

            <button
              type="button"
              tabIndex={-1}
              aria-label="Honk Matatu Horn"
              title="Matatu Horn [H]"
              onClick={(e) => {
                e.currentTarget.blur();
                onHonkHorn();
              }}
              className="hidden sm:flex w-8 h-8 lg:w-9 lg:h-9 rounded-lg border hud-glass-btn text-amber-400 items-center justify-center cursor-pointer shrink-0"
            >
              <Megaphone className="w-3.5 h-3.5" />
            </button>

            <button
              type="button"
              tabIndex={-1}
              data-testid="perf-toggle-btn"
              aria-label={showPerfCounter ? 'Hide FPS and frame-time monitor' : 'Show FPS and frame-time monitor'}
              aria-pressed={showPerfCounter}
              title="Performance Monitor (FPS / ms) [F]"
              onClick={(e) => {
                e.currentTarget.blur();
                onTogglePerfCounter();
              }}
              className={`hidden sm:flex h-8 lg:h-9 px-2 rounded-lg border items-center gap-1 text-xs font-semibold cursor-pointer whitespace-nowrap transition-colors hud-text-shadow ${
                showPerfCounter
                  ? 'bg-emerald-500/80 text-slate-950 border-emerald-200'
                  : 'hud-glass-btn text-slate-100'
              }`}
            >
              <Activity className={`w-3.5 h-3.5 shrink-0 ${showPerfCounter ? 'text-slate-950' : 'text-emerald-400'}`} />
              <span className="hidden xl:inline text-[10px]">FPS [F]</span>
            </button>

            <button
              type="button"
              tabIndex={-1}
              aria-label={muted ? 'Unmute audio' : 'Mute audio'}
              title="Toggle Audio [M]"
              onClick={(e) => {
                e.currentTarget.blur();
                onToggleMute();
              }}
              className="hidden sm:flex w-8 h-8 lg:w-9 lg:h-9 rounded-lg border hud-glass-btn text-slate-100 items-center justify-center cursor-pointer shrink-0"
            >
              {muted ? <VolumeX className="w-3.5 h-3.5 text-rose-400" /> : <Volume2 className="w-3.5 h-3.5" />}
            </button>

            <button
              type="button"
              tabIndex={-1}
              aria-label={mobileToolsOpen ? 'Close extra controls' : 'More controls'}
              title="More HUD Controls"
              data-testid="mobile-tools-toggle"
              onClick={(e) => {
                e.currentTarget.blur();
                setMobileToolsOpen((prev) => !prev);
              }}
              className={`sm:hidden w-8 h-8 rounded-lg border flex items-center justify-center cursor-pointer shrink-0 ${
                mobileToolsOpen
                  ? 'bg-amber-500/85 text-slate-950 border-amber-300'
                  : 'hud-glass-btn text-slate-100'
              }`}
            >
              {mobileToolsOpen ? <X className="w-4 h-4" /> : <MoreHorizontal className="w-4 h-4" />}
            </button>

            <button
              type="button"
              tabIndex={-1}
              aria-label="Pause game"
              title="Pause [Esc / P]"
              onClick={(e) => {
                e.currentTarget.blur();
                onTogglePause();
              }}
              className="w-8 h-8 lg:w-9 lg:h-9 rounded-lg border hud-glass-btn text-slate-100 flex items-center justify-center cursor-pointer shrink-0"
            >
              <Pause className="w-3.5 h-3.5" />
            </button>

            {mobileToolsOpen && (
              <div className="sm:hidden absolute top-full right-0 mt-1.5 z-30 flex items-center gap-1 rounded-xl bg-slate-950/92 border border-white/25 shadow-2xl p-1.5">
              <button
                type="button"
                tabIndex={-1}
                aria-label="Controls and sensitivity"
                onClick={() => {
                  setMobileToolsOpen(false);
                  onOpenSettings();
                }}
                className="w-8 h-8 rounded-lg bg-white/5 border border-white/10 text-amber-400 flex items-center justify-center cursor-pointer"
              >
                <SlidersHorizontal className="w-3.5 h-3.5" />
              </button>
              <button
                type="button"
                tabIndex={-1}
                aria-label="Toggle touch controls"
                onClick={() => {
                  setMobileToolsOpen(false);
                  onToggleTouchControls();
                }}
                className={`w-8 h-8 rounded-lg border flex items-center justify-center cursor-pointer ${
                  showTouchControls
                    ? 'bg-amber-500 text-slate-950 border-amber-400'
                    : 'bg-white/5 border-white/10 text-slate-100'
                }`}
              >
                <Gamepad2 className="w-4 h-4" />
              </button>
              <button
                type="button"
                tabIndex={-1}
                data-testid="mobile-perf-toggle-btn"
                aria-label="Toggle FPS and frame-time monitor"
                aria-pressed={showPerfCounter}
                onClick={() => {
                  setMobileToolsOpen(false);
                  onTogglePerfCounter();
                }}
                className={`w-8 h-8 rounded-lg border flex items-center justify-center cursor-pointer ${
                  showPerfCounter
                    ? 'bg-emerald-500 text-slate-950 border-emerald-300'
                    : 'bg-white/5 border-white/10 text-emerald-400'
                }`}
              >
                <Activity className="w-3.5 h-3.5" />
              </button>
              <button
                type="button"
                tabIndex={-1}
                aria-label="Honk horn"
                onClick={() => onHonkHorn()}
                className="w-8 h-8 rounded-lg bg-white/5 border border-white/10 text-amber-400 flex items-center justify-center cursor-pointer"
              >
                <Megaphone className="w-3.5 h-3.5" />
              </button>
              <button
                type="button"
                tabIndex={-1}
                aria-label={muted ? 'Unmute audio' : 'Mute audio'}
                onClick={() => onToggleMute()}
                className="w-8 h-8 rounded-lg bg-white/5 border border-white/10 text-slate-100 flex items-center justify-center cursor-pointer"
              >
                {muted ? <VolumeX className="w-3.5 h-3.5 text-rose-400" /> : <Volume2 className="w-3.5 h-3.5" />}
              </button>
            </div>
          )}
          </div>

          {showPerfCounter && (
            <div
              data-testid="hud-perf-counter"
              aria-live="off"
              className="rounded-lg hud-glass-subtle hud-text-shadow px-2 py-0.5 text-[10px] font-mono font-semibold tabular-nums text-emerald-300/95 flex items-center gap-1.5 whitespace-nowrap"
            >
              <span
                className={`w-1.5 h-1.5 rounded-full shrink-0 ${
                  (telemetry?.fps ?? 60) >= 48
                    ? 'bg-emerald-400'
                    : (telemetry?.fps ?? 60) >= 28
                      ? 'bg-amber-400'
                      : 'bg-rose-400'
                }`}
              />
              <span>{telemetry?.fps ?? 60} FPS</span>
              <span className="text-slate-400">·</span>
              <span className="text-slate-200">{(telemetry?.frameTimeMs ?? 16.7).toFixed(1)} ms</span>
            </div>
          )}

          <div
            data-testid="weather-compact-badge"
            className={`hidden sm:block lg:hidden rounded-lg hud-glass-subtle hud-text-shadow px-2 py-0.5 text-[10px] font-bold uppercase tracking-wider ${
              weather === 'rainy'
                ? 'border-sky-400/50 text-sky-200'
                : weather === 'foggy'
                  ? 'border-slate-300/45 text-slate-100'
                  : 'border-white/20 text-amber-300'
            }`}
          >
            {weatherProfile.shortLabel} · {gripPercent}% GRIP · {weatherProfile.visibilityMeters}m
          </div>
        </div>
      </div>

      {/* Screen-Edge Off-Axis Rival Direction Identifiers (tucked upper-sideways away from main intersection sightline) */}
      {mode === 'circuit' && countdown < 0 && leftWingRival && (
        <div
          data-testid="edge-direction-left"
          className="fixed left-1.5 sm:left-3 top-[27%] sm:top-[37%] z-10 pointer-events-none flex items-center gap-1.5 sm:gap-2 hud-glass-subtle hud-text-shadow border-amber-400/50 rounded-lg px-2 py-1 sm:px-2.5 sm:py-1.5"
        >
          <span className="text-amber-400 font-bold text-xs sm:text-sm">◀</span>
          <span
            className="w-2 h-2 sm:w-2.5 sm:h-2.5 rounded-full shrink-0"
            style={{ backgroundColor: leftWingRival.color }}
          />
          <div className="leading-tight">
            <div className="text-[10px] sm:text-[11px] font-bold text-white whitespace-nowrap">
              {leftWingRival.shortName} · {leftWingRival.distanceMeters}m
            </div>
            <div className="hidden sm:block text-[10px] text-amber-300">{leftWingRival.streetName}</div>
          </div>
        </div>
      )}

      {mode === 'circuit' && countdown < 0 && rightWingRival && (
        <div
          data-testid="edge-direction-right"
          className="fixed right-1.5 sm:right-3 top-[27%] sm:top-[37%] z-10 pointer-events-none flex items-center gap-1.5 sm:gap-2 hud-glass-subtle hud-text-shadow border-amber-400/50 rounded-lg px-2 py-1 sm:px-2.5 sm:py-1.5"
        >
          <div className="leading-tight text-right">
            <div className="text-[10px] sm:text-[11px] font-bold text-white whitespace-nowrap">
              {rightWingRival.shortName} · {rightWingRival.distanceMeters}m
            </div>
            <div className="hidden sm:block text-[10px] text-amber-300">{rightWingRival.streetName}</div>
          </div>
          <span
            className="w-2 h-2 sm:w-2.5 sm:h-2.5 rounded-full shrink-0"
            style={{ backgroundColor: rightWingRival.color }}
          />
          <span className="text-amber-400 font-bold text-xs sm:text-sm">▶</span>
        </div>
      )}

      {/* Immersive 3-2-1-GO Race Start Visual Countdown Overlay (translucent glassmorphism over center road) */}
      {countdown >= 0 && (
        <div
          data-testid="race-countdown-overlay"
          className="fixed inset-0 z-10 flex items-center justify-center pointer-events-none select-none"
        >
          <div
            className={`hud-glass hud-text-shadow border-2 rounded-2xl px-5 py-3 md:px-9 md:py-5 text-center min-w-[230px] md:min-w-[290px] ${
              countdown === 0
                ? 'border-emerald-400/80 shadow-emerald-500/25'
                : countdown === 1
                  ? 'border-rose-500/80 shadow-rose-500/25'
                  : 'border-amber-400/75 shadow-amber-500/20'
            }`}
          >
            {/* 5-Pod Starting Gantry Lights */}
            <div className="flex items-center justify-center gap-2.5 md:gap-3 mb-2 md:mb-3 px-3 py-1.5 md:px-4 md:py-2 rounded-xl bg-black/60 border border-white/10">
              {[1, 2, 3, 4, 5].map((pod) => {
                const litRedCount = countdown === 3 ? 2 : countdown === 2 ? 4 : countdown === 1 ? 5 : 0;
                const isGreen = countdown === 0;
                const isRed = !isGreen && pod <= litRedCount;
                return (
                  <span
                    key={pod}
                    className={`w-4 h-4 md:w-5 md:h-5 rounded-full border transition-all duration-150 ${
                      isGreen
                        ? 'bg-emerald-400 border-emerald-200 shadow-[0_0_16px_rgba(52,211,153,0.95)]'
                        : isRed
                          ? 'bg-red-500 border-red-200 shadow-[0_0_16px_rgba(239,68,68,0.95)]'
                          : 'bg-slate-800 border-white/15'
                    }`}
                  />
                );
              })}
            </div>

            {/* Scaled Countdown Digit / GO! */}
            <div
              className={`text-5xl md:text-7xl font-bold tracking-wider leading-none transition-transform duration-100 ${
                countdown === 0
                  ? 'text-emerald-400'
                  : countdown === 1
                    ? 'text-rose-400'
                    : 'text-amber-400'
              }`}
              style={{
                fontFamily: 'Chakra Petch, sans-serif',
                transform: `scale(${countdownScale.toFixed(3)})`,
              }}
            >
              {countdown === 0 ? 'GO!' : countdown}
            </div>

            {/* Beat Progress Bar */}
            <div className="mt-3 h-1.5 w-full rounded-full bg-white/10 overflow-hidden">
              <div
                className={`h-full transition-none ${
                  countdown === 0
                    ? 'bg-emerald-400'
                    : countdown === 1
                      ? 'bg-rose-500'
                      : 'bg-amber-400'
                }`}
                style={{ width: `${Math.round(countdownProgress * 100)}%` }}
              />
            </div>

            <div className="mt-2.5 text-xs font-bold uppercase tracking-widest">
              {countdown === 0 ? (
                <span className="text-emerald-300">
                  {autoDrive
                    ? 'AUTO-DRIVE ENGAGED · W ACCEL · S BRAKE'
                    : 'FULL THROTTLE · NAIROBI GP LIVE'}
                </span>
              ) : activeInputs?.throttle ? (
                <span className="text-amber-300">REVVING {rpm} RPM · LAUNCH BOOST ARMED</span>
              ) : (
                <span className="text-slate-300">
                  {autoDrive
                    ? 'AUTO-DRIVE ARMED · HOLD W / ↑ TO ACCEL'
                    : 'HOLD W / ↑ TO ACCELERATE'}
                </span>
              )}
            </div>
          </div>
        </div>
      )}

      {/* Bottom Row: Ergonomic Opposite-Sides Steering & Pedals within Safe Viewport Bounds */}
      <div className="relative flex items-end justify-between gap-1.5 sm:gap-3 w-full">
        {/* FAR LEFT SIDE: Steer Left (◀) cleanly in bottom-left corner, Brake & Drift stacked compactly above */}
        <div
          data-testid="left-controls-cluster"
          className="flex flex-col items-start gap-2 sm:gap-4 pointer-events-auto select-none shrink-0"
        >
          {showTouchControls ? (
            <>
              <div className="flex items-center gap-1.5 sm:gap-3">
                <button
                  type="button"
                  tabIndex={-1}
                  aria-label="Brake or Reverse"
                  {...bindPad('brake')}
                  className={`h-8 sm:h-11 px-2 sm:px-4 rounded-xl border font-bold text-[10px] sm:text-xs uppercase cursor-pointer transition-colors flex items-center gap-1 hud-text-shadow ${
                    activeInputs?.brake
                      ? 'bg-rose-500/90 text-white border-rose-200'
                      : 'hud-glass-btn border-rose-400/55 text-rose-200'
                  }`}
                >
                  <span>▼</span>
                  <span>BRAKE</span>
                </button>
                <button
                  type="button"
                  tabIndex={-1}
                  aria-label="Handbrake Drift"
                  {...bindPad('drift')}
                  className={`h-8 sm:h-11 px-2 sm:px-3.5 rounded-xl border font-bold text-[10px] sm:text-xs uppercase tracking-wider cursor-pointer transition-colors hud-text-shadow ${
                    activeInputs?.drift
                      ? 'bg-amber-400/90 text-slate-950 border-amber-200'
                      : 'hud-glass-btn text-amber-300'
                  }`}
                >
                  DRIFT
                </button>
                {autoDrive && (
                  <span
                    data-testid="hud-autodrive-badge"
                    className="hidden sm:inline-flex px-2.5 py-1 rounded-lg hud-glass-subtle border-emerald-400/50 text-emerald-300 text-[10px] font-bold uppercase tracking-wider"
                  >
                    AUTO-DRIVE
                  </span>
                )}
              </div>
              <button
                type="button"
                tabIndex={-1}
                aria-label="Steer Left"
                {...bindPad('left')}
                className={`w-[60px] h-[60px] sm:w-[72px] sm:h-[72px] rounded-2xl border-2 font-bold text-2xl sm:text-3xl cursor-pointer transition-colors flex items-center justify-center hud-text-shadow ${
                  activeInputs?.left
                    ? 'bg-amber-400/90 text-slate-950 border-amber-200'
                    : 'hud-glass-btn text-white'
                }`}
              >
                ◀
              </button>
            </>
          ) : (
            <div className="flex flex-col items-start gap-2.5 hud-glass rounded-2xl p-2 sm:p-2.5 text-[11px] font-semibold hud-text-shadow">
              <div className="hidden sm:flex items-center gap-2">
                <button
                  type="button"
                  tabIndex={-1}
                  aria-label="Brake or Reverse"
                  {...bindPad('brake')}
                  className={`px-3 py-1.5 rounded-lg border cursor-pointer transition-colors ${
                    activeInputs?.brake
                      ? 'bg-rose-500/85 text-white border-rose-300'
                      : 'bg-rose-500/20 hover:bg-rose-500/35 border-rose-400/50 text-rose-200'
                  }`}
                >
                  S / ▼ BRAKE
                </button>
                <button
                  type="button"
                  tabIndex={-1}
                  aria-label="Handbrake Drift"
                  {...bindPad('drift')}
                  className={`px-3 py-1.5 rounded-lg border cursor-pointer transition-colors ${
                    activeInputs?.drift
                      ? 'bg-amber-400/90 text-slate-950 border-amber-300'
                      : 'bg-white/10 text-amber-300 border-white/20 hover:bg-white/20'
                  }`}
                >
                  SPACE DRIFT
                </button>
                {autoDrive && (
                  <span
                    data-testid="hud-autodrive-badge"
                    className="px-2 py-1 rounded bg-emerald-500/25 border border-emerald-400/45 text-emerald-300 text-[10px] font-bold uppercase tracking-wider"
                  >
                    AUTO-DRIVE
                  </span>
                )}
              </div>
              <div className="flex items-center gap-2.5">
                <button
                  type="button"
                  tabIndex={-1}
                  aria-label="Steer Left"
                  {...bindPad('left')}
                  className={`h-11 sm:h-12 px-3 sm:px-5 rounded-xl border-2 font-bold text-xs sm:text-sm cursor-pointer transition-colors ${
                    activeInputs?.left
                      ? 'bg-amber-400/90 text-slate-950 border-amber-200'
                      : 'bg-white/12 text-white border-white/28 hover:bg-white/20'
                  }`}
                >
                  ◀ A / LEFT
                </button>
                <span className="text-slate-300 hidden lg:inline">T Weather · R Reset · O Tune</span>
              </div>
            </div>
          )}
        </div>

        {/* SPEEDOMETER CLUSTER: Dead-centered on narrow portrait screens with translucent crystal dial face + RPM gear pod */}
        <div className="absolute left-1/2 -translate-x-1/2 bottom-0 sm:static sm:translate-x-0 md:ml-auto md:mr-4 lg:mr-5 shrink-0 hud-glass hud-text-shadow rounded-2xl p-1 sm:p-2 lg:px-4 lg:py-3 flex items-center gap-1 sm:gap-2.5 lg:gap-3">
          <CircularSpeedometer
            kmh={kmh}
            rpm={telemetry?.rpm}
            isBoosting={Boolean(telemetry?.isBoosting)}
            isDrifting={Boolean(telemetry?.isDrifting)}
          />
          <GearIndicator
            kmh={kmh}
            rpm={telemetry?.rpm}
            gear={telemetry?.gear}
            isBoosting={Boolean(telemetry?.isBoosting)}
            throttle={isThrottleActive}
            isBraking={isBrakingActive}
          />

          {/* Compact Static Gear Ratio & Power Efficiency Display on Tablet (sm–md) */}
          <div
            data-testid="gear-ratio-efficiency-compact"
            className="hidden sm:flex lg:hidden flex-col justify-between h-[104px] min-w-[66px] rounded-xl border border-white/15 bg-slate-950/55 px-2 py-2"
          >
            <div>
              <div className="text-[8px] uppercase tracking-wider text-slate-400">RATIO</div>
              <div className="font-mono text-[11px] font-bold text-slate-100 tabular-nums">
                {gearMetrics.gearRatioLabel}
              </div>
            </div>
            <div>
              <div className="text-[8px] uppercase tracking-wider text-slate-400">PWR EFF</div>
              <div
                className={`font-mono text-[11px] font-bold tabular-nums ${
                  telemetry?.isBoosting
                    ? 'text-sky-300'
                    : gearMetrics.engineEfficiencyPct >= 85
                      ? 'text-emerald-300'
                      : gearMetrics.engineEfficiencyPct >= 65
                        ? 'text-amber-300'
                        : 'text-slate-300'
                }`}
              >
                {gearMetrics.engineEfficiencyPct}%
              </div>
              <div className="h-1 w-full rounded-full bg-white/10 overflow-hidden mt-1">
                <div
                  className={`h-full transition-[width] duration-75 ${
                    telemetry?.isBoosting
                      ? 'bg-sky-400'
                      : gearMetrics.engineEfficiencyPct >= 85
                        ? 'bg-emerald-400'
                        : gearMetrics.engineEfficiencyPct >= 65
                          ? 'bg-amber-400'
                          : 'bg-slate-400'
                  }`}
                  style={{ width: `${Math.max(4, gearMetrics.engineEfficiencyPct)}%` }}
                />
              </div>
            </div>
          </div>

          {/* Companion Telemetry Stack: RPM, Gear Ratio & Power Efficiency, NOS, Engine Temp & Traction State */}
          <div className="hidden lg:flex flex-col justify-between min-w-[144px] gap-1.5">
            <div className="flex items-baseline justify-between gap-2">
              <span className="text-[10px] uppercase tracking-wider text-slate-400">ENGINE RPM</span>
              <span className="font-mono text-sm font-bold text-slate-100 tabular-nums">
                {rpm}
              </span>
            </div>

            <div
              data-testid="gear-ratio-efficiency"
              className="rounded-lg bg-slate-950/45 border border-white/12 px-2 py-1"
            >
              <div className="flex items-center justify-between gap-2 text-[9px] uppercase tracking-wider text-slate-400">
                <span>RATIO</span>
                <span>PWR EFF · {gearMetrics.efficiencyLabel}</span>
              </div>
              <div className="flex items-baseline justify-between gap-2 mt-0.5">
                <span
                  data-testid="gear-ratio-value"
                  className="font-mono text-xs font-bold text-slate-100 tabular-nums"
                >
                  {gearMetrics.gearRatioLabel}
                </span>
                <span
                  data-testid="engine-efficiency-value"
                  className={`font-mono text-xs font-bold tabular-nums ${
                    telemetry?.isBoosting
                      ? 'text-sky-300'
                      : gearMetrics.engineEfficiencyPct >= 85
                        ? 'text-emerald-300'
                        : gearMetrics.engineEfficiencyPct >= 65
                          ? 'text-amber-300'
                          : 'text-slate-300'
                  }`}
                >
                  {gearMetrics.engineEfficiencyPct}%
                </span>
              </div>
              <div className="h-1 w-full rounded-full bg-white/10 overflow-hidden mt-1">
                <div
                  className={`h-full transition-[width] duration-75 ${
                    telemetry?.isBoosting
                      ? 'bg-sky-400'
                      : gearMetrics.engineEfficiencyPct >= 85
                        ? 'bg-emerald-400'
                        : gearMetrics.engineEfficiencyPct >= 65
                          ? 'bg-amber-400'
                          : 'bg-slate-400'
                  }`}
                  style={{ width: `${Math.max(4, gearMetrics.engineEfficiencyPct)}%` }}
                />
              </div>
            </div>

            <div>
              <div className="flex items-center justify-between text-[10px] text-slate-400 mb-1">
                <span>NITROUS [SHIFT]</span>
                <span
                  className={`font-mono font-bold tabular-nums ${
                    nitroPhase === 'active'
                      ? 'text-amber-300'
                      : nitroPhase === 'cooldown'
                        ? 'text-slate-400'
                        : 'text-sky-300'
                  }`}
                >
                  {nitroPhase === 'active'
                    ? `${nitroTimer.toFixed(1)}s`
                    : nitroPhase === 'cooldown'
                      ? `COOL ${nitroTimer.toFixed(1)}s`
                      : `${nitroPct}%`}
                </span>
              </div>
              <div className="h-1.5 w-full rounded-full bg-white/10 overflow-hidden">
                <div
                  className={`h-full transition-[width] duration-75 ${
                    nitroPhase === 'active'
                      ? 'bg-amber-400'
                      : nitroPhase === 'cooldown'
                        ? 'bg-slate-400'
                        : 'bg-sky-400'
                  }`}
                  style={{ width: `${nitroProgressPct}%` }}
                />
              </div>
            </div>

            {/* Dynamic Engine Temperature Gauge */}
            <div data-testid="engine-temp-gauge">
              <div className="flex items-center justify-between text-[10px] mb-1">
                <span className="inline-flex items-center gap-1 text-slate-400">
                  <Thermometer
                    className={`w-3 h-3 ${
                      engineTemp >= 80
                        ? 'text-rose-400'
                        : engineTemp >= 45
                          ? 'text-amber-400'
                          : 'text-emerald-400'
                    }`}
                  />
                  <span>ENG TEMP</span>
                </span>
                <span
                  data-testid="engine-temp-value"
                  className={`font-mono font-bold tabular-nums ${
                    engineTemp >= 80
                      ? 'text-rose-400'
                      : engineTemp >= 45
                        ? 'text-amber-300'
                        : 'text-emerald-300'
                  }`}
                >
                  {engineTempCelsius}°C
                </span>
              </div>
              <div className="h-1.5 w-full rounded-full bg-white/10 overflow-hidden">
                <div
                  data-testid="engine-temp-fill"
                  className={`h-full transition-[width] duration-75 ${
                    engineTemp >= 85
                      ? 'bg-gradient-to-r from-amber-400 via-orange-500 to-rose-500'
                      : engineTemp >= 45
                        ? 'bg-gradient-to-r from-emerald-400 to-amber-400'
                        : 'bg-emerald-400'
                  }`}
                  style={{ width: `${Math.max(4, engineTemp)}%` }}
                />
              </div>
            </div>

            <div
              className={`text-[10px] font-bold uppercase tracking-wider px-2 py-1 rounded border text-center ${
                engineTemp >= 88
                  ? 'bg-rose-500/20 border-rose-400/60 text-rose-300 animate-pulse'
                  : nitroPhase === 'active'
                    ? 'bg-amber-500/20 border-amber-400/60 text-amber-300'
                    : telemetry?.isDrifting
                      ? 'bg-amber-500/20 border-amber-400/50 text-amber-300'
                      : onFinalSprint
                        ? 'bg-emerald-500/20 border-emerald-400/60 text-emerald-300'
                        : 'bg-emerald-500/15 border-emerald-400/35 text-emerald-400'
              }`}
            >
              {engineTemp >= 88
                ? `ENG ${engineTempState}`
                : nitroPhase === 'active'
                  ? `NITRO SURGE ${nitroTimer.toFixed(1)}s`
                  : telemetry?.isDrifting
                    ? 'POWER SLIDE'
                    : onFinalSprint
                      ? 'FINAL SPRINT 🏁'
                      : 'TRACTION GRIP'}
            </div>
          </div>
        </div>

        {/* FAR RIGHT SIDE: Steer Right (▶) comfortably inside right thumb zone, ACCEL directly above & NITRO beside/above */}
        <div
          data-testid="right-controls-cluster"
          className="pointer-events-auto select-none flex flex-col items-end gap-2 sm:gap-4 shrink-0"
        >
          {showTouchControls ? (
            <>
              <div className="flex flex-col sm:flex-row items-end sm:items-center gap-1.5 sm:gap-3">
                <button
                  type="button"
                  tabIndex={-1}
                  data-testid="nitrous-btn"
                  data-nitro-phase={nitroPhase}
                  aria-label="Trigger Nitrous Boost"
                  disabled={nitroPhase === 'cooldown' || countdown > 0}
                  onClick={(e) => {
                    e.currentTarget.blur();
                    onTriggerNitrous();
                  }}
                  className={`relative overflow-hidden h-7 sm:h-11 px-2.5 sm:px-3.5 rounded-xl border font-bold text-[10px] sm:text-xs uppercase flex items-center gap-1 transition-colors hud-text-shadow ${
                    nitroPhase === 'active'
                      ? 'bg-amber-400/90 text-slate-950 border-amber-200 shadow-[0_0_16px_rgba(251,191,36,0.6)] cursor-default'
                      : nitroPhase === 'cooldown' || countdown > 0
                        ? 'hud-glass-subtle border-slate-500/50 text-slate-300 cursor-not-allowed opacity-85'
                        : 'hud-glass-btn border-sky-400/70 text-sky-200 cursor-pointer'
                  }`}
                >
                  <Flame
                    className={`w-3 h-3 sm:w-3.5 sm:h-3.5 shrink-0 ${
                      nitroPhase === 'active' ? 'text-slate-950' : nitroPhase === 'cooldown' ? 'text-slate-400' : 'text-sky-300'
                    }`}
                  />
                  <span className="tabular-nums whitespace-nowrap">
                    {nitroPhase === 'active'
                      ? `${nitroTimer.toFixed(1)}s`
                      : nitroPhase === 'cooldown'
                        ? `${nitroTimer.toFixed(1)}s`
                        : 'NITRO'}
                  </span>
                  <span
                    className={`absolute left-0 bottom-0 h-0.5 sm:h-1 transition-[width] duration-75 ${
                      nitroPhase === 'active'
                        ? 'bg-slate-950/60'
                        : nitroPhase === 'cooldown'
                          ? 'bg-amber-400/80'
                          : 'bg-sky-400'
                    }`}
                    style={{ width: `${nitroProgressPct}%` }}
                  />
                </button>
                <button
                  type="button"
                  tabIndex={-1}
                  aria-label="Accelerate"
                  {...bindPad('throttle')}
                  className={`h-10 sm:h-11 min-w-[82px] sm:min-w-0 px-3 sm:px-5 rounded-xl border font-bold text-xs uppercase cursor-pointer transition-colors flex items-center justify-center gap-1 shadow-lg ${
                    activeInputs?.throttle
                      ? 'bg-emerald-400/95 text-slate-950 border-emerald-200'
                      : 'bg-emerald-500/70 hover:bg-emerald-400/80 border-emerald-300/75 text-white hud-text-shadow'
                  }`}
                >
                  <span>▲</span>
                  <span>ACCEL</span>
                </button>
              </div>
              <button
                type="button"
                tabIndex={-1}
                aria-label="Steer Right"
                {...bindPad('right')}
                className={`w-[60px] h-[60px] sm:w-[72px] sm:h-[72px] rounded-2xl border-2 font-bold text-2xl sm:text-3xl cursor-pointer transition-colors flex items-center justify-center hud-text-shadow ${
                  activeInputs?.right
                    ? 'bg-amber-400/90 text-slate-950 border-amber-200'
                    : 'hud-glass-btn text-white'
                }`}
              >
                ▶
              </button>
            </>
          ) : (
            <div className="flex flex-col items-end gap-1.5 sm:gap-2.5 hud-glass hud-text-shadow rounded-2xl p-1.5 sm:p-2.5 text-[10px] sm:text-[11px] font-semibold">
              <div className="flex items-center gap-2">
                <button
                  type="button"
                  tabIndex={-1}
                  data-testid="nitrous-btn"
                  data-nitro-phase={nitroPhase}
                  aria-label="Trigger Nitrous Boost"
                  disabled={nitroPhase === 'cooldown' || countdown > 0}
                  onClick={(e) => {
                    e.currentTarget.blur();
                    onTriggerNitrous();
                  }}
                  className={`relative overflow-hidden px-2 sm:px-3 py-1 sm:py-1.5 rounded-lg border font-bold uppercase flex items-center gap-1 sm:gap-1.5 transition-colors ${
                    nitroPhase === 'active'
                      ? 'bg-amber-400/90 text-slate-950 border-amber-200 shadow-[0_0_16px_rgba(251,191,36,0.55)] cursor-default'
                      : nitroPhase === 'cooldown' || countdown > 0
                        ? 'bg-slate-900/55 border-slate-500/50 text-slate-400 cursor-not-allowed opacity-85'
                        : 'bg-sky-500/25 hover:bg-sky-500/40 border-sky-400/65 text-sky-100 cursor-pointer'
                  }`}
                >
                  <Flame className="w-3 h-3 sm:w-3.5 sm:h-3.5 shrink-0" />
                  <span className="tabular-nums whitespace-nowrap sm:hidden">
                    {nitroPhase === 'active' || nitroPhase === 'cooldown'
                      ? `${nitroTimer.toFixed(1)}s`
                      : 'NITRO'}
                  </span>
                  <span className="hidden sm:inline tabular-nums whitespace-nowrap">
                    {nitroPhase === 'active'
                      ? `ACTIVE ${nitroTimer.toFixed(1)}s`
                      : nitroPhase === 'cooldown'
                        ? `COOL ${nitroTimer.toFixed(1)}s`
                        : 'NITROUS [SHIFT]'}
                  </span>
                  <span
                    className={`absolute left-0 bottom-0 h-0.5 transition-[width] duration-75 ${
                      nitroPhase === 'active'
                        ? 'bg-slate-950/60'
                        : nitroPhase === 'cooldown'
                          ? 'bg-amber-400'
                          : 'bg-sky-400'
                    }`}
                    style={{ width: `${nitroProgressPct}%` }}
                  />
                </button>
                <button
                  type="button"
                  tabIndex={-1}
                  aria-label="Accelerate"
                  {...bindPad('throttle')}
                  className={`hidden sm:flex px-3.5 py-1.5 rounded-lg border font-bold uppercase cursor-pointer items-center gap-1 transition-colors ${
                    activeInputs?.throttle
                      ? 'bg-emerald-400/95 text-slate-950 border-emerald-200'
                      : 'bg-emerald-500/65 hover:bg-emerald-400/80 border-emerald-300/75 text-white hud-text-shadow'
                  }`}
                >
                  <span>W / ▲ ACCEL</span>
                </button>
              </div>
              <button
                type="button"
                tabIndex={-1}
                aria-label="Steer Right"
                {...bindPad('right')}
                className={`h-10 sm:h-12 px-2.5 sm:px-5 rounded-xl border-2 font-bold text-xs sm:text-sm cursor-pointer transition-colors ${
                  activeInputs?.right
                    ? 'bg-amber-400/90 text-slate-950 border-amber-200'
                    : 'bg-white/12 text-white border-white/28 hover:bg-white/20'
                }`}
              >
                <span className="sm:hidden">D ▶</span>
                <span className="hidden sm:inline">RIGHT / D ▶</span>
              </button>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
