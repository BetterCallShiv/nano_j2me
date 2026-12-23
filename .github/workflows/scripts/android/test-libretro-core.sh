#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 1 ]; then
	echo "Syntax: $0 <build-directory>"
	exit 1
fi

SOURCE=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)
BUILD="$1"
TESTS="test_thread_lifecycle test_timer test_timer_fairness test_monitor_compat test_lifecycle test_text_input test_save_form_scroll test_heap_bounds test_midi test_gm test_amr test_mp3"

cmake -S "$SOURCE" -B "$BUILD" \
	-DCMAKE_BUILD_TYPE=Release \
	-DNJ_BUILD_LIBRETRO=ON \
	-DNJ_BUILD_TESTS=ON \
	-DNJ_BUILD_CLI=OFF \
	-DNJ_BUILD_SDL2=OFF \
	-DNJ_BUILD_EMBEDDED_PORTS=OFF \
	-DNJ_BUILD_POSIX_NETWORK=OFF \
	-DNJ_MIDI_GM=ON
cmake --build "$BUILD" -j "$(nproc)" --target nano_j2me_libretro test_libretro_frontend $TESTS
ctest --test-dir "$BUILD" --output-on-failure --no-tests=error -R "^(${TESTS// /|})$"

CORE=$(find "$BUILD" -name nano_j2me_libretro.so -type f | head -1)
FRONTEND=$(find "$BUILD" -name test_libretro_frontend -type f | head -1)
test -n "$CORE" -a -n "$FRONTEND"

GAMES="$BUILD/games"
SAVES="$BUILD/saves"
mkdir -p "$GAMES" "$SAVES"
bash "$SOURCE/tools/make_featuredemo_jar.sh" "$GAMES/one.jar"
for name in "Дум РПГ" "Симс 2" "极品飞车16" "Game v1.0" "Game v1.2"; do
	cp "$GAMES/one.jar" "$GAMES/$name.jar"
	"$FRONTEND" --core "$CORE" --jar "$GAMES/$name.jar" --frames 60 --legacy-options --save-dir "$SAVES" > "$BUILD/frontend.log" || { cat "$BUILD/frontend.log"; exit 1; }
	test -d "$SAVES/nano_j2me/$name" || { echo "::error title=Save folder::no own folder for $name"; exit 1; }
done
for size in 96x65 128x128 176x208 240x400 360x640 480x800 640x360; do
	"$FRONTEND" --core "$CORE" --jar "$GAMES/one.jar" --frames 60 --legacy-options --save-dir "$SAVES" \
		--set "nano_j2me_screen=$size" --expect-screen "$size" --expect-canvas "$size" > "$BUILD/frontend.log" || { cat "$BUILD/frontend.log"; exit 1; }
done
echo "::notice title=Tests::all passed"
