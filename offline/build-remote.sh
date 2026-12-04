#!/usr/bin/env bash
# In the devkit container, after build-runtime.sh. Builds the NRO whose ns2text
# and ns2image modules call the PC gateway (ai-server/ns2ai.py) over the
# hotspot instead of running models on the console (native_remote.cpp).
set -euo pipefail
cd "$(dirname "$0")"
source "$DEVKITPRO/switch2vars.sh"
# Same love-nx patches as build-linked.sh (module registration + link hook).
patches=(register-native.patch register-text.patch link-native.patch)
applied=-1
for ((i=${#patches[@]}-1; i>=0; i--)); do
 if git -C ../love-nx apply --reverse --check "$PWD/${patches[i]}" 2>/dev/null; then applied=$i; break; fi
done
for ((i=applied+1; i<${#patches[@]}; i++)); do
 git -C ../love-nx apply --check "$PWD/${patches[i]}"
 git -C ../love-nx apply "$PWD/${patches[i]}"
done
love_build="${LOVE_BUILD_DIR:-../build/love-remote}"
output="${NRO_OUTPUT:-../dist/gen1recomp-remote-ai.nro}"
base="$DEVKITPRO/portlibs/switch"
aarch64-none-elf-cmake -S ../love-nx/repo/love -B "$love_build" \
 -DCMAKE_BUILD_TYPE=Release \
 -DCMAKE_EXE_LINKER_FLAGS="-L$DEVKITPRO/portlibs/switch2/lib -L$base/lib -L$DEVKITPRO/libounce/lib -fPIE -specs=$DEVKITPRO/libounce/switch.specs -Wl,-Map=$PWD/../build/runtime-remote.map" \
 -DCMAKE_C_FLAGS="$CFLAGS $CPPFLAGS -I$base/include/freetype2 -I$base/include/SDL2" \
 -DCMAKE_CXX_FLAGS="$CXXFLAGS $CPPFLAGS -I$base/include/freetype2 -I$base/include/SDL2" \
 -DPHYSFS_LIBRARY="$base/lib/libphysfs.a" \
 -DOPENAL_LIBRARY="$base/lib/libopenal.a" \
 -DFREETYPE_LIBRARY="$base/lib/libfreetype.a;$base/lib/libharfbuzz.a" \
 -DLUAJIT_LIBRARY="$PWD/../build/luajit/src/libluajit.a" \
 -DLUAJIT_INCLUDE_DIR="$PWD/../love-nx/repo/luajit/src" \
 -DNS2_OFFLINE_SOURCE="$PWD" -DNS2_AI_REMOTE=ON
cmake --build "$love_build" -j"${JOBS:-4}"
"$DEVKITPRO/tools/bin/elf2nro" "$love_build/love.elf" "$output" \
 --icon=../love-nx/icon.jpg --nacp=../dist/gen1recomp.nacp
