#!/usr/bin/env bash
# Run inside ns2-ounce-devkit:local with this directory mounted at /src.
set -euo pipefail
cd "$(dirname "$0")"
source "$DEVKITPRO/switch2vars.sh"
mkdir -p build/luajit dist
cp -au love-nx/repo/luajit/. build/luajit/
make -C build/luajit/src -j"${JOBS:-4}" libluajit.a \
  CROSS=aarch64-none-elf- CFLAGS= LDFLAGS= LIBS= TARGET_SYS=SWITCH BUILDMODE=static \
  XCFLAGS='-DLJ_TARGET_CONSOLE=1 -DLUAJIT_DISABLE_JIT -DLUAJIT_USE_SYSMALLOC' \
  TARGET_CFLAGS="$CFLAGS $CPPFLAGS" TARGET_LDFLAGS="$LDFLAGS" TARGET_LIBS="$LIBS"
base="$DEVKITPRO/portlibs/switch"
aarch64-none-elf-cmake -S love-nx/repo/love -B build/love \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_EXE_LINKER_FLAGS="-L$DEVKITPRO/portlibs/switch2/lib -L$base/lib -L$DEVKITPRO/libounce/lib -fPIE -specs=$DEVKITPRO/libounce/switch.specs -Wl,-Map=$PWD/build/runtime.map" \
  -DCMAKE_C_FLAGS="$CFLAGS $CPPFLAGS -I$base/include/freetype2 -I$base/include/SDL2" \
  -DCMAKE_CXX_FLAGS="$CXXFLAGS $CPPFLAGS -I$base/include/freetype2 -I$base/include/SDL2" \
  -DPHYSFS_LIBRARY="$base/lib/libphysfs.a" \
  -DOPENAL_LIBRARY="$base/lib/libopenal.a" \
  -DFREETYPE_LIBRARY="$base/lib/libfreetype.a;$base/lib/libharfbuzz.a" \
  -DLUAJIT_LIBRARY="$PWD/build/luajit/src/libluajit.a" \
  -DLUAJIT_INCLUDE_DIR="$PWD/love-nx/repo/luajit/src"
cmake --build build/love -j"${JOBS:-4}"
"$DEVKITPRO/tools/bin/nacptool" --create 'Gen1Recomp Switch 2' 'Gen1Recomp / LOVE contributors' '0.1.0' dist/gen1recomp.nacp
"$DEVKITPRO/tools/bin/elf2nro" build/love/love.elf dist/gen1recomp.nro \
  --icon=love-nx/icon.jpg --nacp=dist/gen1recomp.nacp
