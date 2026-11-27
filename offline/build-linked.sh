#!/usr/bin/env bash
# In the devkit container, after the normal runtime and image library builds.
set -euo pipefail
cd "$(dirname "$0")"
source "$DEVKITPRO/switch2vars.sh"
source_dir="${1:?Pass pinned stable-diffusion.cpp source directory}"
image_build="${2:?Pass its Switch 2 build directory}"
text_source="${3:?Pass the pinned Dory llama.cpp checkout}"
text_build="${4:?Pass the build-native-text.sh output directory}"
[[ "$(git -C "$source_dir" rev-parse HEAD)" == 532d2c15c430a785a712b2d94281f04e733008a4 ]]
# The patches stack (register-text.patch edits lines register-native.patch
# added), so check from the newest: once one is present, the older ones are.
patches=(register-native.patch register-text.patch link-native.patch)
applied=-1
for ((i=${#patches[@]}-1; i>=0; i--)); do
 if git -C ../love-nx apply --reverse --check "$PWD/${patches[i]}" 2>/dev/null; then applied=$i; break; fi
done
for ((i=applied+1; i<${#patches[@]}; i++)); do
 git -C ../love-nx apply --check "$PWD/${patches[i]}"
 git -C ../love-nx apply "$PWD/${patches[i]}"
done
source ./gpu-build.sh
love_build="${LOVE_BUILD_DIR:-../build/love}"
output="${NRO_OUTPUT:-../dist/gen1recomp-image-experimental.nro}"
aarch64-none-elf-cmake -S ../love-nx/repo/love -B "$love_build" \
 -DNS2_OFFLINE_SOURCE="$PWD" -DNS2_IMAGE_SOURCE="$source_dir" \
 -DNS2_IMAGE_BUILD="$image_build" \
 -DNS2_TEXT_SOURCE="$text_source" -DNS2_TEXT_BUILD="$text_build" \
 -DNS2_GPU_BUILD="$NS2_GPU_BUILD"
cmake --build "$love_build" -j"${JOBS:-4}"
# Separate experimental output; do not replace dist/gen1recomp.nro.
"$DEVKITPRO/tools/bin/elf2nro" "$love_build/love.elf" "$output" \
 --icon=../love-nx/icon.jpg --nacp=../dist/gen1recomp.nacp
