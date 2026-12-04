#!/usr/bin/env bash
# Inside ns2-ounce-devkit:local; supply the pinned stable-diffusion.cpp checkout.
set -euo pipefail
cd "$(dirname "$0")"
source "$DEVKITPRO/switch2vars.sh"
source_dir="${1:?Pass stable-diffusion.cpp source directory}"
expected=532d2c15c430a785a712b2d94281f04e733008a4
[[ "$(git -C "$source_dir" rev-parse HEAD)" == "$expected" ]]
source ./gpu-build.sh
ns2_apply_ggml_patch "$source_dir"
# IMAGE_GPU=1 adds ggml-vulkan on OunceVK (NVK); GLSLC must run on the build host.
gpu=()
# Passing CMAKE_C(XX)_FLAGS replaces the devkit toolchain's own flags, so they
# are restored first. Without -mtp=soft a thread_local reads tpidr_el0, which
# Horizon leaves at 0: sd's first API call (sd_ctx_opt_create) wrote to
# address 0x610 and the console closed the app (Dec 1, no log possible).
abi="$CXXFLAGS -D__SWITCH__ -D__SWITCH2__"
cxxflags="$abi -I$PWD/compat"
build=../build/image
if [[ "${IMAGE_GPU:-0}" == 1 ]]; then
 build=${IMAGE_BUILD_DIR:-../build/image-vulkan}
 portlib="$DEVKITPRO/portlibs/switch2"
 gpu=(-DSD_VULKAN=ON -DVulkan_INCLUDE_DIR="${VULKAN_HEADERS:?Set VULKAN_HEADERS to Khronos Vulkan-Headers v1.4.354 include (has vulkan.hpp; C headers identical to OunceVK)}" -DVulkan_LIBRARY="$portlib/lib/libvulkan.a"
  -DVulkan_GLSLC_EXECUTABLE="${GLSLC:?Set GLSLC to a host glslc}"
  -DGGML_VULKAN_SHADERS_GEN_TOOLCHAIN="$PWD/host-shadergen.cmake"
  -DSPIRV-Headers_DIR="${SPIRV_HEADERS_DIR:?Set SPIRV_HEADERS_DIR (header-only, host copy)}")
 # Horizon has no dlopen: the dispatcher starts from the linked vkGetInstanceProcAddr.
 # Newlib lacks F_DUPFD_CLOEXEC; only ggml's multi-GPU fd exchange uses it (one GPU here).
 cxxflags+=" -isystem $SPIRV_HEADERS_DIR/../../../include -DVULKAN_HPP_ENABLE_DYNAMIC_LOADER_TOOL=0 -DF_DUPFD_CLOEXEC=F_DUPFD"
fi
# Cortex-A78C: Armv8.2-A with dot product and FP16 arithmetic (CPU fallback speed).
aarch64-none-elf-cmake -S "$source_dir" -B "$build" "${gpu[@]}" \
 -DCMAKE_USER_MAKE_RULES_OVERRIDE="$PWD/object-names.cmake" \
 -DSD_BUILD_EXAMPLES=OFF -DSD_WEBP=OFF -DSD_WEBM=OFF \
 -DGGML_OPENMP=OFF -DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16 \
 -DGGML_BACKEND_DL=OFF -DCMAKE_C_FLAGS="${CFLAGS} -D__SWITCH__ -D__SWITCH2__" -DCMAKE_CXX_FLAGS="$cxxflags"
cmake --build "$build" -j"${JOBS:-4}"
aarch64-none-elf-g++ $CXXFLAGS $CPPFLAGS -std=c++17 -DNS2_GPU_BUILD="\"$NS2_GPU_BUILD\"" \
 -I"$source_dir/include" -I"$source_dir/ggml/include" -I../love-nx/repo/luajit/src \
 -c native_image.cpp -o "$build/native_image.o"
