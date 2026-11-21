#!/usr/bin/env bash
# Inside ns2-ounce-devkit:local; supply the pinned stable-diffusion.cpp checkout.
set -euo pipefail
cd "$(dirname "$0")"
source "$DEVKITPRO/switch2vars.sh"
source_dir="${1:?Pass stable-diffusion.cpp source directory}"
expected=532d2c15c430a785a712b2d94281f04e733008a4
[[ "$(git -C "$source_dir" rev-parse HEAD)" == "$expected" ]]
aarch64-none-elf-cmake -S "$source_dir" -B ../build/image \
 -DCMAKE_USER_MAKE_RULES_OVERRIDE="$PWD/object-names.cmake" \
 -DSD_BUILD_EXAMPLES=OFF -DSD_WEBP=OFF -DSD_WEBM=OFF \
 -DGGML_OPENMP=OFF -DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8-a \
 -DGGML_BACKEND_DL=OFF -DCMAKE_CXX_FLAGS="-I$PWD/compat"
cmake --build ../build/image -j"${JOBS:-4}"
aarch64-none-elf-g++ $CXXFLAGS $CPPFLAGS -std=c++17 \
 -I"$source_dir/include" -I../love-nx/repo/luajit/src \
 -c native_image.cpp -o ../build/image/native_image.o
