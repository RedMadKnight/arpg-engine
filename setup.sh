#!/usr/bin/env bash
# Sets up the engine on Linux (x86_64): asks for the folder of your game's .cpk files, downloads
# Godot, fetches godot-cpp, builds the native module, imports the project and writes start-game.sh.
#
#   ./setup.sh [--game DIR] [--no-launch] [--rebuild]
#
# Needs: curl, unzip, sha512sum, cmake 3.17+, a C++17 compiler (g++ or clang++), and git or a
# network connection for godot-cpp. On Debian/Ubuntu: sudo apt install curl unzip cmake g++ git;
# on Fedora: sudo dnf install curl unzip cmake gcc-c++ git
set -euo pipefail

GODOT_VERSION="4.7.2"
GODOT_CPP_COMMIT="e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77"   # native/godot-cpp, as the repository pins it
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GODOT_DIR="$ROOT/tools/godot"
GODOT="$GODOT_DIR/Godot_v${GODOT_VERSION}-stable_linux.x86_64"
LIBRARY="$ROOT/bin/libd3native.linux.template_release.x86_64.so"
GAME_DIR=""
LAUNCH=1
REBUILD=0

while [ $# -gt 0 ]; do
	case "$1" in
		--game) GAME_DIR="$2"; shift 2 ;;
		--no-launch) LAUNCH=0; shift ;;
		--rebuild) REBUILD=1; shift ;;
		*) echo "unknown option: $1"; exit 1 ;;
	esac
done

step() { printf '\n== %s\n' "$1"; }
fail() { echo "$1" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || fail "Missing: $1 ($2)"; }

# --- 1. the game folder ---
step "The game folder"
has_game() {
	[ -f "$1/Common.cpk" ] && [ -f "$1/CoreCommon.cpk" ] && return 0
	[ -f "$1/.build.info" ] && [ -d "$1/Data" ] && return 0
	[ "$(basename "$1" | tr A-Z a-z)" = data ] && [ -f "$1/../.build.info" ] && return 0
	[ -d "$1" ] && [ -n "$(find "$1" -iname '*.mpq' -print -quit 2>/dev/null)" ]
}
while [ -z "$GAME_DIR" ] || ! has_game "$GAME_DIR"; do
	[ -n "$GAME_DIR" ] && echo "No Common.cpk and CoreCommon.cpk, and no PC copy (.build.info or .mpq files), in: $GAME_DIR"
	read -r -p "Folder with the game's .cpk files (Act1.cpk, Common.cpk, CoreCommon.cpk ...), or a PC copy's folder (with .build.info, or .mpq files): " GAME_DIR
	GAME_DIR="${GAME_DIR%\"}"; GAME_DIR="${GAME_DIR#\"}"
done
GAME_DIR="$(cd "$GAME_DIR" && pwd)"
echo "Game files: $GAME_DIR"

# --- 2. Godot ---
step "Godot $GODOT_VERSION"
if [ -x "$GODOT" ]; then
	echo "Already in tools/godot"
else
	need curl "to download Godot"; need unzip "to unpack Godot"; need sha512sum "to check the download"
	mkdir -p "$GODOT_DIR"
	ZIP_NAME="Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip"
	BASE="https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable"
	echo "Downloading $BASE/$ZIP_NAME"
	curl -fL --progress-bar -o "$GODOT_DIR/$ZIP_NAME" "$BASE/$ZIP_NAME"
	curl -fsSL -o "$GODOT_DIR/SHA512-SUMS.txt" "$BASE/SHA512-SUMS.txt"
	(cd "$GODOT_DIR" && grep " $ZIP_NAME\$" SHA512-SUMS.txt | sha512sum -c -) || { rm -f "$GODOT_DIR/$ZIP_NAME"; fail "The Godot download does not match its SHA-512: removed"; }
	unzip -o -q "$GODOT_DIR/$ZIP_NAME" -d "$GODOT_DIR"
	rm -f "$GODOT_DIR/$ZIP_NAME" "$GODOT_DIR/SHA512-SUMS.txt"
	chmod +x "$GODOT"
fi

# --- 3. godot-cpp ---
step "godot-cpp"
CPP_DIR="$ROOT/native/godot-cpp"
if [ -f "$CPP_DIR/CMakeLists.txt" ]; then
	echo "Already in native/godot-cpp"
elif command -v git >/dev/null 2>&1 && [ -e "$ROOT/.git" ]; then
	git -C "$ROOT" submodule update --init native/godot-cpp
else
	need curl "to download godot-cpp"; need unzip "to unpack godot-cpp"
	curl -fL -o "$ROOT/native/godot-cpp.zip" "https://github.com/godotengine/godot-cpp/archive/$GODOT_CPP_COMMIT.zip"
	rm -rf "$CPP_DIR" "$ROOT/native/godot-cpp-unpack"
	unzip -q "$ROOT/native/godot-cpp.zip" -d "$ROOT/native/godot-cpp-unpack"
	mv "$ROOT/native/godot-cpp-unpack/godot-cpp-$GODOT_CPP_COMMIT" "$CPP_DIR"
	rm -rf "$ROOT/native/godot-cpp.zip" "$ROOT/native/godot-cpp-unpack"
fi

# --- 4 and 5. the native module ---
if [ "$REBUILD" = 1 ] || [ ! -f "$LIBRARY" ]; then
	step "Building the native module (a few minutes the first time)"
	need cmake "sudo apt install cmake"
	command -v c++ >/dev/null 2>&1 || command -v g++ >/dev/null 2>&1 || command -v clang++ >/dev/null 2>&1 || fail "Missing: a C++ compiler (sudo apt install g++)"
	# godot-cpp links libstdc++ statically; Fedora and its relatives ship no static libstdc++
	# (libstdc++-static), so link it as a shared library there: the module is built on this machine
	CXX_CMD="${CXX:-$(command -v c++ || command -v g++ || command -v clang++)}"
	mkdir -p "$ROOT/native/build"
	STATIC_CPP=ON
	echo 'int main() { return 0; }' > "$ROOT/native/build/static-probe.cpp"
	if ! "$CXX_CMD" -static-libgcc -static-libstdc++ "$ROOT/native/build/static-probe.cpp" -o "$ROOT/native/build/static-probe" >/dev/null 2>&1; then
		STATIC_CPP=OFF
		echo "No static libstdc++ here: the module links the system's libstdc++"
	fi
	rm -f "$ROOT/native/build/static-probe.cpp" "$ROOT/native/build/static-probe"
	cmake -S "$ROOT/native" -B "$ROOT/native/build" -DCMAKE_BUILD_TYPE=Release -DGODOTCPP_USE_STATIC_CPP="$STATIC_CPP"
	# a bare --parallel lets make start every job at once and runs out of memory: one job per core,
	# and no more than one per 1.5 GB of free memory
	JOBS="$(nproc 2>/dev/null || echo 2)"
	MEM_KB="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || true)"
	if [ -n "$MEM_KB" ]; then
		MEM_JOBS=$(( MEM_KB / 1572864 )); [ "$MEM_JOBS" -lt 1 ] && MEM_JOBS=1
		[ "$MEM_JOBS" -lt "$JOBS" ] && JOBS="$MEM_JOBS"
	fi
	echo "Building with $JOBS jobs"
	cmake --build "$ROOT/native/build" --config Release --parallel "$JOBS"
else
	step "Native module"
	echo "Already built (use --rebuild to build it again)"
fi
[ -f "$LIBRARY" ] || fail "No $LIBRARY after the build"

# --- 6. the project's import ---
step "Importing the project"
"$GODOT" --headless --path "$ROOT" --import >/dev/null 2>&1 || true
echo "Done"

# --- 7. the launcher ---
step "start-game.sh"
cat > "$ROOT/start-game.sh" <<EOF
#!/usr/bin/env bash
# Written by setup.sh: starts the game with your game folder.
cd "\$(dirname "\${BASH_SOURCE[0]}")"
exec "./tools/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64" --path . -- --game="$GAME_DIR"
EOF
chmod +x "$ROOT/start-game.sh"
echo "Start the game with ./start-game.sh"

if [ "$LAUNCH" = 1 ]; then
	step "Starting the game"
	"$ROOT/start-game.sh" &
fi
