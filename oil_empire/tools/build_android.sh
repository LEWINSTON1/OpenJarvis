#!/usr/bin/env bash
# Builds the Android version from a clean copy of the project.
#
#   tools/build_android.sh apk <out.apk>   test build, signed with the local debug key
#   tools/build_android.sh aab <out.aab>   bundle for Google Play
#
# Needs: Godot 4.7.2 with export templates, JDK 17+, ANDROID_HOME with
# platform 36, build-tools 36 and NDK 29.0.14206865.
#
# The bundle is UNSIGNED unless your own upload key is given in the
# environment (never in the repository):
#   GODOT_ANDROID_KEYSTORE_RELEASE_PATH, _USER (alias), _PASSWORD
set -euo pipefail
kind="$1"; out="$(realpath -m "$2")"
here="$(cd "$(dirname "$0")/.." && pwd)"
: "${ANDROID_HOME:?set ANDROID_HOME to the Android SDK}"
work="${ANDROID_WORK:-$(mktemp -d)}"
rm -rf "$work/p"
mkdir -p "$work/p" "$(dirname "$out")"
tar -C "$here" --exclude ./.godot --exclude ./android --exclude ./build -cf - . | tar -C "$work/p" -xf -
cd "$work/p"
if [ "$kind" = aab ]; then
  tpl="$HOME/.local/share/godot/export_templates/4.7.2.stable"
  mkdir -p android/build
  unzip -oq "$tpl/android_source.zip" -d android/build
  cp "$tpl/version.txt" android/.build_version; touch android/build/.gdignore
  if [ -n "${GODOT_ANDROID_KEYSTORE_RELEASE_PATH:-}" ]; then
    python3 - <<'PY'
s = open("export_presets.cfg").read(); a = s.index("[preset.2]")
open("export_presets.cfg", "w").write(s[:a] + s[a:].replace("package/signed=false", "package/signed=true"))
PY
  fi
fi
godot --headless --path . --import >/dev/null 2>&1 || true
if [ "$kind" = aab ]; then
  godot --headless --path . --export-release "Android AAB (Google Play)" "$out"
else
  godot --headless --path . --export-debug "Android APK (test)" "$out"
fi
ls -la "$out"
