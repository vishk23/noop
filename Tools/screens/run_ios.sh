#!/usr/bin/env bash
# iOS half of the page capture: every registered page (docs/fork/pages.json) in every language, scrolled to its
# end, with the visible texts and screenshots per viewport, on one named simulator.
#
# Writes the plan (Tools/screens/ios_plan.py), builds the NOOPiOSScreens scheme once, runs the UI test
# (NOOPiOSUITests/ScreenCaptureTests) once per appearance with the simulator switched to it, then turns the
# result into artifacts/screens/<run>/ios/<lang>/<page folder>/texts.json and refreshes manifest.json.
#
# Usage: Tools/screens/run_ios.sh [--run NAME] [--tier core|extended|all | --pages "tab:today goals ..."]
#          [--langs "de ru" | all] [--pseudo] [--appearance light|dark|both] [--shots "en de" | all | none]
#          [--simulator "iPhone 17 Pro"] [--derived DIR] [--attach] [--skip-build] [--max-viewports N]
#
# Then: python3 Tools/i18n_screen_scan.py artifacts/screens/<run> --platform ios
#
# Needs Xcode, xcodegen and the named simulator (NOOP_IOS_SIMULATOR, as Tools/local-tests.sh). Builds with
# CODE_SIGNING_ALLOWED=NO like local-tests.sh; pass --sign to let Xcode sign the test runner instead.
# The run takes a while: each page is a cold start (about 10 s with scrolling), so the core tier in ten
# languages is roughly 40 x 10 x 10 s, about an hour per appearance.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
RUN="$(date +%Y%m%d-%H%M%S)"
TIER="core"
PAGES=""
LANGS="all"
PSEUDO=""
APPEARANCE="light"
SHOTS=""
SIMULATOR="${NOOP_IOS_SIMULATOR:-iPhone 17 Pro}"
DERIVED="$ROOT/build/screens-ios"
ATTACH=""
SKIP_BUILD=0
SIGN=0
MAX_VIEWPORTS=10

usage() { sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    --run) RUN="$2"; shift 2 ;;
    --tier) TIER="$2"; shift 2 ;;
    --pages) PAGES="$2"; shift 2 ;;
    --langs) LANGS="$2"; shift 2 ;;
    --pseudo) PSEUDO="--pseudo"; shift ;;
    --appearance) APPEARANCE="$2"; shift 2 ;;
    --shots) SHOTS="$2"; shift 2 ;;
    --simulator) SIMULATOR="$2"; shift 2 ;;
    --derived) DERIVED="$2"; shift 2 ;;
    --attach) ATTACH="--attach"; shift ;;
    --skip-build) SKIP_BUILD=1; shift ;;
    --sign) SIGN=1; shift ;;
    --max-viewports) MAX_VIEWPORTS="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "run_ios: unknown argument $1" >&2; usage >&2; exit 2 ;;
  esac
done

case "$APPEARANCE" in
  light|dark) APPEARANCES="$APPEARANCE" ;;
  both) APPEARANCES="light dark" ;;
  *) echo "run_ios: --appearance is light, dark or both" >&2; exit 2 ;;
esac

OUT="$ROOT/artifacts/screens/$RUN"
mkdir -p "$OUT/ios" "$DERIVED"
cd "$ROOT"

UDID="$(xcrun simctl list devices available | sed -E 's/^[[:space:]]+//' \
  | grep -F "$SIMULATOR (" | sed -E 's/.*\(([0-9A-Fa-f-]{36})\).*/\1/' | head -1)"
if [ -z "$UDID" ]; then
  echo "run_ios: no available simulator named \"$SIMULATOR\" (set NOOP_IOS_SIMULATOR or --simulator)" >&2
  exit 1
fi
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null

SIGNING=(CODE_SIGNING_ALLOWED=NO)
[ "$SIGN" = 1 ] && SIGNING=()
DEST="platform=iOS Simulator,id=$UDID"

if [ "$SKIP_BUILD" = 0 ]; then
  [ -d Strand.xcodeproj ] && [ Strand.xcodeproj -nt project.yml ] || xcodegen generate >/dev/null
  echo "run_ios: building NOOPiOSScreens for \"$SIMULATOR\""
  xcodebuild -project Strand.xcodeproj -scheme NOOPiOSScreens -destination "$DEST" \
    -derivedDataPath "$DERIVED" ${SIGNING[@]+"${SIGNING[@]}"} build-for-testing -quiet
fi

PLAN_ARGS=(--out "$OUT" --tier "$TIER" --langs "$LANGS" --max-viewports "$MAX_VIEWPORTS")
[ -n "$PAGES" ] && PLAN_ARGS+=(--pages "$PAGES")
[ -n "$SHOTS" ] && PLAN_ARGS+=(--shots "$SHOTS")
[ -n "$PSEUDO" ] && PLAN_ARGS+=("$PSEUDO")
[ -n "$ATTACH" ] && PLAN_ARGS+=("$ATTACH")

STATUS=0
for appearance in $APPEARANCES; do
  plan="$OUT/ios/plan-$appearance.json"
  (cd Tools && python3 -m screens.ios_plan "${PLAN_ARGS[@]}" --appearance "$appearance") > "$plan"
  xcrun simctl ui "$UDID" appearance "$appearance"
  result="$OUT/ios/result-$appearance.xcresult"
  rm -rf "$result"
  echo "run_ios: capturing ($appearance), plan $plan"
  TEST_RUNNER_NOOP_SCREENS_PLAN="$plan" xcodebuild -project Strand.xcodeproj -scheme NOOPiOSScreens \
    -destination "$DEST" -derivedDataPath "$DERIVED" ${SIGNING[@]+"${SIGNING[@]}"} \
    -only-testing:NOOPiOSUITests/ScreenCaptureTests/testCapturePages -resultBundlePath "$result" \
    test-without-building || STATUS=$?
  if [ -n "$ATTACH" ]; then
    "$ROOT/Tools/screens/export_ios.sh" "$result" "$OUT"
  fi
done
xcrun simctl ui "$UDID" appearance light

(cd Tools && python3 -m screens.ios_export --run "$OUT")
echo "run_ios: $OUT (scan: python3 Tools/i18n_screen_scan.py $OUT --platform ios)"
exit "$STATUS"
