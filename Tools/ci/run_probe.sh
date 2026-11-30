#!/usr/bin/env bash
# Runs a headless Godot probe scene and gates on the probe's own output.
#
# Why this wrapper exists: Godot 4.7.2's headless build occasionally deadlocks
# inside its *engine shutdown* after a run that swapped several 3D scenes. The
# probe has already printed its result and called quit() at that point; the
# process simply never exits. Repeat runs of `session_probe.tscn` on the CI
# image hang this way roughly half the time, while `vehicle_probe.tscn` (no
# scene swapping) never does.
#
# So the wrapper distinguishes the two cases:
#   * probe completed and reported 0 failures  -> pass, with an explicit note
#     when the hang happened after the result;
#   * anything else (failed checks, crash, hang before the result) -> fail.
#
# Usage: Tools/ci/run_probe.sh <godot-binary> <project-dir> <scene> [timeout-s]
set -uo pipefail

godot_bin="${1:?godot binary required}"
project_dir="${2:?project directory required}"
scene="${3:?scene path required}"
timeout_s="${4:-240}"

log_file="$(mktemp -t godot-probe-XXXXXX.log)"
trap 'rm -f "$log_file"' EXIT

timeout "$timeout_s" "$godot_bin" --headless --path "$project_dir" "$scene" 2>&1 | tee "$log_file"
status="${PIPESTATUS[0]}"

if [ "$status" -eq 0 ]; then
  exit 0
fi

if [ "$status" -eq 124 ] \
  && grep -qE 'probe: [0-9]+ checks, 0 failed' "$log_file" \
  && grep -q 'quitting with code 0' "$log_file"; then
  echo ""
  echo "NOTE: the probe finished every check with 0 failures, but the headless"
  echo "      engine hung during shutdown and was stopped by the timeout."
  echo "      Treating the run as passed; see Documentation/Migration/GATE2_VEHICLE.md."
  exit 0
fi

exit "$status"
