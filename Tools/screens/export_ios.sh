#!/usr/bin/env bash
# Export the page-capture attachments of an iOS test result into the shared layout.
#
# Usage: Tools/screens/export_ios.sh <result.xcresult> <run folder (artifacts/screens/<run>)>
#
# ScreenCaptureTests attaches its files when it cannot write the host folder the plan names, or when the plan
# asks for it (run_ios.sh --attach). `xcresulttool export attachments` (Xcode 16 and later) writes them with a
# manifest.json naming each one; ios_export.py reads the names (noopscreen__<lang>__<appearance>__<page>__<part>),
# copies each file to <run>/ios/<lang>/<page>/ and writes texts.json and manifest.json.
set -euo pipefail

if [ $# -ne 2 ]; then
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
fi
RESULT="$1"
RUN_DIR="$(cd "$2" && pwd)"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
EXPORT="$(mktemp -d "${TMPDIR:-/tmp}/noop-screens.XXXXXX")"
trap 'rm -rf "$EXPORT"' EXIT

xcrun xcresulttool export attachments --path "$RESULT" --output-path "$EXPORT"
(cd "$ROOT/Tools" && python3 -m screens.ios_export --run "$RUN_DIR" --attachments "$EXPORT")
