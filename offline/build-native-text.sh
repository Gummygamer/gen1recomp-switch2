#!/usr/bin/env bash
# Inside ns2-ounce-devkit:local. Cross-builds libllama from the pinned Dory
# llama.cpp fork (NVIDIA Nemotron Labs Dory support, ggml-org/llama.cpp#30306)
# against the image engine's ggml, so the NRO carries one ggml (with the
# OunceVK Vulkan backend) for both models.
#   bash build-native-text.sh <dory llama.cpp checkout> <stable-diffusion.cpp checkout> <out dir>
set -euo pipefail
cd "$(dirname "$0")"
source "$DEVKITPRO/switch2vars.sh"
dory="${1:?Pass the Dory llama.cpp checkout}"
sd="${2:?Pass the stable-diffusion.cpp checkout}"
out="${3:?Pass the output directory}"
[[ "$(git -C "$dory" rev-parse HEAD)" == 98a74c97ea09ac72f6ceda1559808fc0a2f447ce ]]
[[ "$(git -C "$sd" rev-parse HEAD)" == 532d2c15c430a785a712b2d94281f04e733008a4 ]]
source ./gpu-build.sh
ns2_apply_ggml_patch "$sd"
# Source tree: the fork with ggml replaced by the image engine's copy.
tree="$out/src"
mkdir -p "$tree"
for entry in "$dory"/*; do
 name="$(basename "$entry")"
 [[ "$name" == ggml ]] || ln -sfn "$entry" "$tree/$name"
done
ln -sfn "$sd/ggml" "$tree/ggml"
# GGML_MAX_NAME must match stable-diffusion.cpp's ggml (ggml_tensor layout).
# Passing CMAKE_C(XX)_FLAGS replaces the devkit toolchain's own flags, so they
# are restored first. Without -mtp=soft a thread_local reads tpidr_el0, which
# Horizon leaves at 0: sd's first API call (sd_ctx_opt_create) wrote to
# address 0x610 and the console closed the app (Dec 1, no log possible).
abi="$CXXFLAGS -D__SWITCH__ -D__SWITCH2__"
flags="$abi -I$PWD/compat -DGGML_MAX_NAME=160"
aarch64-none-elf-cmake -S "$tree" -B "$out/build" \
 -DCMAKE_USER_MAKE_RULES_OVERRIDE="$PWD/object-names.cmake" \
 -DLLAMA_BUILD_TESTS=OFF -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_TOOLS=OFF \
 -DLLAMA_BUILD_SERVER=OFF -DLLAMA_CURL=OFF -DLLAMA_OPENSSL=OFF -DBUILD_SHARED_LIBS=OFF \
 -DGGML_OPENMP=OFF -DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16 \
 -DGGML_BACKEND_DL=OFF -DCMAKE_C_FLAGS="$flags" -DCMAKE_CXX_FLAGS="$flags"
cmake --build "$out/build" --target llama -j"${JOBS:-4}"
aarch64-none-elf-g++ $CXXFLAGS $CPPFLAGS -std=c++17 -DGGML_MAX_NAME=160 -DNS2_GPU_BUILD="\"$NS2_GPU_BUILD\"" -I. \
 -I"$dory/include" -I"$sd/ggml/include" -I../love-nx/repo/luajit/src \
 -c native_text.cpp -o "$out/native_text.o"
find "$out/build" -name 'libllama.a'
