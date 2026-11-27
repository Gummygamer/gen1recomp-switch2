# Sourced by build-native.sh and build-native-text.sh (cwd: offline/).
# Applies the bounded-submission patch to the shared ggml (idempotent) and
# sets NS2_GPU_BUILD: one id for both bridges, derived from the sources that
# decide GPU behaviour, so a new build retries the GPU and an old record of a
# GPU fault (models/gpu-state) does not carry over.
ns2_apply_ggml_patch() {
 local ggml="$1/ggml"
 if ! git -C "$ggml" apply --reverse --check "$PWD/ggml-vulkan-submit.patch" 2>/dev/null; then
  git -C "$ggml" apply --check "$PWD/ggml-vulkan-submit.patch"
  git -C "$ggml" apply "$PWD/ggml-vulkan-submit.patch"
 fi
}
NS2_GPU_BUILD="$(cat native_gpu.h native_gpu_policy_table.h ggml-vulkan-submit.patch native_text.cpp native_image.cpp | sha256sum | cut -c1-16)"
