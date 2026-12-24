#!/usr/bin/env bash
# Builds llama.cpp for the Android core (2026-12-12): the same pinned release as the iOS XCFramework
# (Tools/bootstrap-nomic.sh, LLAMA_TAG), CPU only, arm64, 16 KB pages. Prints the install prefix
# (<prefix>/include/llama.h, <prefix>/lib/libllama.so and the ggml libraries) on its last line.
# Called by build-swift-core.sh with the NDK path.
set -euo pipefail

NDK="${1:?usage: build-llama.sh <ndk> <build-dir>}"
BUILD="${2:?usage: build-llama.sh <ndk> <build-dir>}"
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
LLAMA_TAG="$(sed -n 's/^LLAMA_TAG="\(.*\)"$/\1/p' "$ROOT/Tools/bootstrap-nomic.sh")"
LLAMA_SRC_SHA256="${LLAMA_SRC_SHA256_OVERRIDE:-b0561f612eb32816bcfc5ee5556f54f9b21201d7b45563ee169c795fef05a5a1}"
PREFIX="$BUILD/llama-$LLAMA_TAG"

if [ -f "$PREFIX/lib/libllama.so" ] && [ -f "$PREFIX/include/llama.h" ]; then echo "$PREFIX"; exit 0; fi

mkdir -p "$BUILD"
ARCHIVE="$BUILD/llama-$LLAMA_TAG.tar.gz"
if [ ! -f "$ARCHIVE" ]; then
  curl -fsSL "https://github.com/ggml-org/llama.cpp/archive/refs/tags/$LLAMA_TAG.tar.gz" -o "$ARCHIVE.download"
  mv "$ARCHIVE.download" "$ARCHIVE"
fi
echo "$LLAMA_SRC_SHA256  $ARCHIVE" | shasum -a 256 -c - >/dev/null \
  || { echo "build-llama: checksum mismatch for $ARCHIVE" >&2; exit 1; }
SRC="$BUILD/llama.cpp-$LLAMA_TAG"
[ -d "$SRC" ] || tar -xzf "$ARCHIVE" -C "$BUILD"

cmake -S "$SRC" -B "$SRC/build-android" \
  -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-28 \
  -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=ON \
  -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_SERVER=OFF -DLLAMA_BUILD_TOOLS=OFF \
  -DLLAMA_BUILD_APP=OFF -DLLAMA_BUILD_COMMON=OFF -DLLAMA_BUILD_UI=OFF -DLLAMA_OPENSSL=OFF -DLLAMA_CURL=OFF -DGGML_OPENMP=OFF -DGGML_NATIVE=OFF \
  -DCMAKE_SHARED_LINKER_FLAGS="-Wl,-z,max-page-size=16384" \
  -DCMAKE_INSTALL_PREFIX="$PREFIX" >/dev/null
cmake --build "$SRC/build-android" --config Release -j "$(sysctl -n hw.ncpu 2>/dev/null || nproc)" >/dev/null
cmake --install "$SRC/build-android" >/dev/null
echo "$PREFIX"
