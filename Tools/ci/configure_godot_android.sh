#!/usr/bin/env bash
# Point a freshly imported Godot 4.7 project at the Java/Android SDKs installed on
# the runner. Godot stores these in Editor Settings (not just environment
# variables), so CI must write them explicitly before an Android export.
#
# Usage: Tools/ci/configure_godot_android.sh <godot-binary> <project-directory>
# Requires: JAVA_HOME, and ANDROID_SDK_ROOT or ANDROID_HOME.
set -euo pipefail

GODOT_BIN="${1:?usage: configure_godot_android.sh <godot-binary> <project-directory>}"
PROJECT_DIR="${2:?usage: configure_godot_android.sh <godot-binary> <project-directory>}"

if [[ -z "${JAVA_HOME:-}" ]]; then
  echo "::error::JAVA_HOME is not set; Godot needs a JDK 17 path for Android export." >&2
  exit 1
fi

SDK_ROOT="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
if [[ -z "${SDK_ROOT}" ]]; then
  echo "::error::Set ANDROID_SDK_ROOT or ANDROID_HOME to the Android SDK path." >&2
  exit 1
fi

# The first editor run creates Editor Settings and imports the project.
"${GODOT_BIN}" --headless --path "${PROJECT_DIR}" --editor --quit

python3 - "${JAVA_HOME}" "${SDK_ROOT}" <<'PY'
import glob
import os
import re
import sys

java_home, sdk_root = sys.argv[1], sys.argv[2]
config_dir = os.path.expanduser("~/.config/godot")
candidates = sorted(glob.glob(os.path.join(config_dir, "editor_settings-*.tres")))
if not candidates:
    sys.exit("Godot editor settings were not created; the import step did not run.")

path = candidates[-1]
text = open(path, encoding="utf-8").read()
values = {
    "export/android/java_sdk_path": java_home,
    "export/android/android_sdk_path": sdk_root,
}
for key, value in values.items():
    pattern = re.compile(rf'^{re.escape(key)} = ".*"$', re.MULTILINE)
    line = f'{key} = "{value}"'
    if pattern.search(text):
        text = pattern.sub(line, text)
    else:
        text = text.replace("[resource]\n", f"[resource]\n{line}\n", 1)
open(path, "w", encoding="utf-8").write(text)
print(f"Configured {path}: Android SDK {sdk_root}, Java SDK {java_home}")
PY

# Re-run the editor so the settings are loaded and the import cache is complete.
"${GODOT_BIN}" --headless --path "${PROJECT_DIR}" --editor --quit
