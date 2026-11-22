#!/usr/bin/env bash
# Bake the on-device sprite model: DreamShaper 8 with the Pokemon pixel-sprite
# LoRA (0.9) and LCM-LoRA (1.0) merged in, quantised to q8_0 (VAE kept f16).
# One file, no runtime LoRAs, 6-8 LCM steps instead of 25.
#   build-form-model.sh <sd-cli> <DreamShaper_8_pruned.safetensors> <lora dir> <out.gguf>
# <lora dir> holds pksp768_V2-1.safetensors and lcm-lora-sdv1-5.safetensors.
set -euo pipefail
cli="$1" base="$2" loras="$3" out="$4"
check() { [[ "$(sha256sum "$1" | cut -d' ' -f1)" == "$2" ]] || { echo "hash mismatch: $1" >&2; exit 1; }; }
check "$base" 879db523c30d3b9017143d56705015e15a2cb5628762c11d086fed9538abd7fd
check "$loras/pksp768_V2-1.safetensors" df8494a9ff9ae96b53ecbcd327aa14626c59d3f573423892a650f9f6c21ab418
check "$loras/lcm-lora-sdv1-5.safetensors" 8f90d840e075ff588a58e22c6586e2ae9a6f7922996ee6649a7f01072333afe4
"$cli" -M convert -m "$base" --lora-model-dir "$loras" \
  -p "<lora:pksp768_V2-1:0.9><lora:lcm-lora-sdv1-5:1>" \
  --type q8_0 --tensor-type-rules '^first_stage_model\.=f16' -o "$out"
check "$out" f1acc41317b3355152cde4c8a6fb83eb0b6500808fbd0d701856c3e8f3ce8154
echo "built $out"
