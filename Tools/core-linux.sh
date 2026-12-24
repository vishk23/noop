#!/usr/bin/env bash
# core-linux.sh — run the Swift package tests that run on Linux, locally and in CI (`core-linux.yml`).
#
#   Tools/core-linux.sh                    # every package under Packages/ that has a test target
#   Tools/core-linux.sh WhoopStore ...     # only these
#
# Every `Packages/*/Package.swift` with a `testTarget` is run unless it is in EXCLUDED below, which names the
# reason it cannot run on Linux. A new package therefore runs here from its first commit, and one that cannot
# fails until it is listed with its reason, rather than going untested without anybody deciding so.
#
# GRDB needs SQLite's snapshot API, which distribution builds commonly omit. The script builds the private
# library `docs/BUILD.md` describes into a cache directory the first time and reuses it afterwards.
#
# Environment:
#   NOOP_SQLITE_SNAPSHOT_DIR  an existing snapshot-enabled SQLite build (libsqlite3.so and sqlite3.h); skips the
#                             download and the build
#   NOOP_CORE_LINUX_CACHE     where that build is cached (default: ${XDG_CACHE_HOME:-~/.cache}/noop-core-linux)
#   NOOP_CORE_LINUX_LOGS      where each package's build and test log goes (default: build/core-linux)
#
# Exits non-zero when any package fails to build, has a failing test, or executes no test at all.
set -euo pipefail
# A failing step inside `$(...)` (the SQLite download, its checksum) stops the script too.
shopt -s inherit_errexit

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# Packages whose tests cannot run on Linux, with the reason; their tests run in `swift-packages.yml` on macOS.
EXCLUDED=(
  "StrandDesign|SwiftUI, Charts and UIKit/AppKit, which exist only on Apple platforms"
  "MuscleMap|SwiftUI views (the vendored MuscleMap package); no SwiftUI on Linux"
)

SQLITE_VERSION=3530400
SQLITE_YEAR=2026
SQLITE_SHA256=b1dd5d74ec7f29055a6684fa06fb3c2f6821c87dd38f9a458dfd2e8a1db28189

reason_excluded() {
  local name="$1" entry
  for entry in "${EXCLUDED[@]}"; do
    if [ "${entry%%|*}" = "$name" ]; then printf '%s' "${entry#*|}"; return 0; fi
  done
  return 1
}

# The snapshot-enabled SQLite, exactly as docs/BUILD.md builds it, into a directory that only appears once complete.
sqlite_dir() {
  if [ -n "${NOOP_SQLITE_SNAPSHOT_DIR:-}" ]; then
    if [ ! -f "$NOOP_SQLITE_SNAPSHOT_DIR/libsqlite3.so" ] || [ ! -f "$NOOP_SQLITE_SNAPSHOT_DIR/sqlite3.h" ]; then
      echo "core-linux: NOOP_SQLITE_SNAPSHOT_DIR=$NOOP_SQLITE_SNAPSHOT_DIR has no libsqlite3.so and sqlite3.h" >&2
      return 1
    fi
    printf '%s' "$NOOP_SQLITE_SNAPSHOT_DIR"
    return 0
  fi
  local cache="${NOOP_CORE_LINUX_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/noop-core-linux}"
  local dir="$cache/sqlite-$SQLITE_VERSION"
  if [ -f "$dir/libsqlite3.so" ] && [ -f "$dir/sqlite3.h" ]; then
    printf '%s' "$dir"
    return 0
  fi
  echo "core-linux: building snapshot-enabled SQLite $SQLITE_VERSION into $dir" >&2
  mkdir -p "$cache"
  local work
  work="$(mktemp -d "$cache/sqlite-build.XXXXXX")"
  curl -fsSLo "$work/sqlite.zip" "https://sqlite.org/$SQLITE_YEAR/sqlite-amalgamation-$SQLITE_VERSION.zip"
  unzip -p "$work/sqlite.zip" "sqlite-amalgamation-$SQLITE_VERSION/sqlite3.c" > "$work/sqlite3.c"
  unzip -p "$work/sqlite.zip" "sqlite-amalgamation-$SQLITE_VERSION/sqlite3.h" > "$work/sqlite3.h"
  echo "$SQLITE_SHA256  $work/sqlite3.c" | sha256sum --check --quiet >&2
  cc -shared -fPIC -DSQLITE_ENABLE_SNAPSHOT=1 "$work/sqlite3.c" -o "$work/libsqlite3.so.0"
  ln -s libsqlite3.so.0 "$work/libsqlite3.so"
  rm -f "$work/sqlite.zip"
  chmod 755 "$work"
  rm -rf "$dir"
  mv "$work" "$dir"
  printf '%s' "$dir"
}

if [ "$(uname -s)" != "Linux" ]; then
  echo "core-linux: this runs the Linux leg; on macOS use swift test or Tools/local-tests.sh" >&2
  exit 1
fi
command -v swift >/dev/null || { echo "core-linux: no swift on PATH (docs/BUILD.md, Swift package tests on Linux)" >&2; exit 1; }

# The packages: the ones named, or every package with a test target.
PACKAGES=()
if [ "$#" -gt 0 ]; then
  for name in "$@"; do
    if [ ! -f "Packages/$name/Package.swift" ]; then echo "core-linux: no package Packages/$name" >&2; exit 1; fi
    if why="$(reason_excluded "$name")"; then echo "core-linux: $name does not run on Linux: $why" >&2; exit 1; fi
    PACKAGES+=("$name")
  done
else
  for manifest in Packages/*/Package.swift; do
    name="$(basename "$(dirname "$manifest")")"
    grep -q 'testTarget' "$manifest" || continue
    reason_excluded "$name" >/dev/null && continue
    PACKAGES+=("$name")
  done
  for entry in "${EXCLUDED[@]}"; do
    name="${entry%%|*}"
    [ -f "Packages/$name/Package.swift" ] || {
      echo "core-linux: EXCLUDED names $name, which is not a package any more; remove the entry" >&2
      exit 1
    }
  done
fi

SQ="$(sqlite_dir)"
export LD_LIBRARY_PATH="$SQ${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
FLAGS=(-Xcc "-I$SQ" -Xlinker "-L$SQ")
LOGS="${NOOP_CORE_LINUX_LOGS:-$ROOT/build/core-linux}"
mkdir -p "$LOGS"

echo "core-linux: $(swift --version 2>/dev/null | head -1)"
echo "core-linux: SQLite from $SQ, logs in $LOGS"
for entry in "${EXCLUDED[@]}"; do
  echo "core-linux: not on Linux: ${entry%%|*} (${entry#*|})"
done

ROWS=()
BAD=0
for name in "${PACKAGES[@]}"; do
  log="$LOGS/$name.log"
  echo "core-linux: $name: building"
  start=$SECONDS
  status=""
  if ! (cd "Packages/$name" && swift build --build-tests "${FLAGS[@]}") > "$log" 2>&1; then
    status="BUILD FAILED"
  else
    echo "core-linux: $name: testing"
    set +e
    (cd "Packages/$name" && swift test --skip-build "${FLAGS[@]}") >> "$log" 2>&1
    code=$?
    set -e
  fi
  seconds=$((SECONDS - start))
  # XCTest's closing summary: "Executed 554 tests, with 1 test skipped and 14 failures (0 unexpected) in ...".
  # Failures there count assertions; the failed tests are counted from their own lines.
  summary="$(grep -E "^[[:space:]]*Executed [0-9]+ tests?, with" "$log" | tail -1 || true)"
  executed="$(printf '%s' "$summary" | sed -nE 's/^[[:space:]]*Executed ([0-9]+) tests?.*/\1/p')"
  skipped="$(printf '%s' "$summary" | sed -nE 's/.*with ([0-9]+) tests? skipped.*/\1/p')"
  failed="$(grep -cE "^Test Case '.*' failed" "$log" || true)"
  # Swift Testing reports beside XCTest; none of the packages uses it today, but its tests count when one does.
  testing="$(grep -E "Test run with [0-9]+ tests?" "$log" | tail -1 | sed -nE 's/.*Test run with ([0-9]+) tests?.*/\1/p' || true)"
  executed=$(( ${executed:-0} + ${testing:-0} ))
  skipped=${skipped:-0}
  if [ -z "$status" ]; then
    if [ "$code" -ne 0 ] || [ "$failed" -gt 0 ]; then
      status="FAILED"
    elif [ "$executed" -eq 0 ]; then
      status="NO TESTS RAN"
    else
      status="passed"
    fi
  fi
  [ "$status" = "passed" ] || BAD=1
  echo "core-linux: $name: $status ($executed executed, $failed failed, $skipped skipped, ${seconds}s)"
  if [ "$status" != "passed" ]; then
    grep -E "error:|^Test Case '.*' failed" "$log" | head -40 >&2 || true
    echo "core-linux: full log: $log" >&2
  fi
  ROWS+=("$(printf '%-16s %-13s %9s %7s %8s %7s' "$name" "$status" "$executed" "$failed" "$skipped" "${seconds}s")")
done

echo
printf '%-16s %-13s %9s %7s %8s %7s\n' "package" "result" "executed" "failed" "skipped" "time"
for row in "${ROWS[@]}"; do echo "$row"; done
for entry in "${EXCLUDED[@]}"; do
  printf '%-16s %-13s %s\n' "${entry%%|*}" "not on Linux" "${entry#*|}"
done

if [ "$BAD" -ne 0 ]; then
  cat >&2 <<'EOF'

core-linux: FAILED. core-linux.yml runs only for the paths it lists, and the package tests also read files
outside Packages/ (Strand/ and StrandTests/ sources linked into NoopCoreJNI, the oracles under
android/app/src/test/resources, docs/*.json). A failure in code this change did not touch can come from an
earlier change to one of those that did not trigger the workflow: check their recent history before
assuming it is this one.
EOF
  exit 1
fi
echo "core-linux: all ${#PACKAGES[@]} packages passed"
