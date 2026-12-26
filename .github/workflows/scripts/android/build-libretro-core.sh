#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 2 ]; then
	echo "Syntax: $0 <build-directory> <output-directory>"
	exit 1
fi

SOURCE=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)
BUILD="$1"
OUTPUT="$2"
TOOLS="$ANDROID_NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
NAME=nano_j2me_libretro_android.so

cmake -S "$SOURCE" -B "$BUILD" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_TOOLCHAIN_FILE="$ANDROID_NDK/build/cmake/android.toolchain.cmake" \
	-DANDROID_ABI="$ANDROID_ABI" \
	-DANDROID_PLATFORM="android-$ANDROID_API" \
	-DCMAKE_SHARED_LINKER_FLAGS=-Wl,-z,max-page-size=16384 \
	-DCMAKE_DISABLE_FIND_PACKAGE_ZLIB=ON \
	-DNJ_BUILD_LIBRETRO=ON \
	-DNJ_BUILD_TESTS=OFF \
	-DNJ_BUILD_CLI=OFF \
	-DNJ_BUILD_SDL2=OFF \
	-DNJ_BUILD_EMBEDDED_PORTS=OFF \
	-DNJ_BUILD_POSIX_NETWORK=OFF \
	-DNJ_MIDI_GM=ON
if ! cmake --build "$BUILD" --target nano_j2me_libretro -j "$(nproc)" 2>&1 | tee "$BUILD.log"; then
	grep -m 5 -E "error:|Error [0-9]" "$BUILD.log" | sed "s/^/::error title=Build failed::/"
	exit 1
fi

CORE=$(find "$BUILD" -name nano_j2me_libretro.so -type f | head -1)
test -n "$CORE"
mkdir -p "$OUTPUT/$ANDROID_ABI"
"$TOOLS/llvm-strip" --strip-unneeded -o "$OUTPUT/$ANDROID_ABI/$NAME" "$CORE"

EXPORTS=$("$TOOLS/llvm-nm" -D --defined-only "$OUTPUT/$ANDROID_ABI/$NAME" | awk '{print $3}' | grep -c '^retro_' || true)
if [ "$EXPORTS" -lt 25 ]; then
	echo "::error title=Exports missing::only $EXPORTS retro functions found"
	exit 1
fi

LOAD_OUTPUT=$("$TOOLS/llvm-readelf" -lW "$OUTPUT/$ANDROID_ABI/$NAME")
echo "$LOAD_OUTPUT" | grep '^  LOAD '
LOAD_COUNT=0
while read -r align; do
	[ -n "$align" ] || continue
	LOAD_COUNT=$((LOAD_COUNT + 1))
	if (( align < 0x4000 )); then
		echo "::error title=Wrong page size::$ANDROID_ABI LOAD segment alignment below 16 KB ($align)"
		exit 1
	fi
done < <(echo "$LOAD_OUTPUT" | awk '$1 == "LOAD" { print $NF }')
if [ "$LOAD_COUNT" -eq 0 ]; then
	echo "::error title=Wrong page size::No LOAD segments found in $ANDROID_ABI core binary"
	exit 1
fi

"$TOOLS/llvm-readelf" -d "$OUTPUT/$ANDROID_ABI/$NAME" | grep NEEDED
(cd "$OUTPUT/$ANDROID_ABI" && zip -9 "../nano_j2me_libretro_android-$ANDROID_ABI.zip" "$NAME")
echo "::notice title=$ANDROID_ABI::$(stat -c %s "$OUTPUT/$ANDROID_ABI/$NAME") bytes, sha256 $(sha256sum "$OUTPUT/$ANDROID_ABI/$NAME" | cut -d' ' -f1)"
