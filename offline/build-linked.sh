#!/usr/bin/env bash
# In the devkit container, after the normal runtime and image library builds.
set -euo pipefail
cd "$(dirname "$0")"
source "$DEVKITPRO/switch2vars.sh"
source_dir="${1:?Pass pinned stable-diffusion.cpp source directory}"
image_build="${2:?Pass its Switch 2 build directory}"
[[ "$(git -C "$source_dir" rev-parse HEAD)" == 532d2c15c430a785a712b2d94281f04e733008a4 ]]
for patch in register-native.patch link-native.patch; do
 if ! git -C ../love-nx apply --reverse --check "$PWD/$patch" 2>/dev/null; then
  git -C ../love-nx apply --check "$PWD/$patch"
  git -C ../love-nx apply "$PWD/$patch"
 fi
done
aarch64-none-elf-cmake -S ../love-nx/repo/love -B ../build/love \
 -DNS2_OFFLINE_SOURCE="$PWD" -DNS2_IMAGE_SOURCE="$source_dir" \
 -DNS2_IMAGE_BUILD="$image_build"
cmake --build ../build/love -j"${JOBS:-4}"
# Separate experimental output; do not replace dist/gen1recomp.nro.
"$DEVKITPRO/tools/bin/elf2nro" ../build/love/love.elf ../dist/gen1recomp-image-experimental.nro \
 --icon=../love-nx/icon.jpg --nacp=../dist/gen1recomp.nacp
