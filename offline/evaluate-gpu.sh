#!/usr/bin/env bash
# Controlled prompt/attention matrix. Select the actual NVIDIA backend from
# sd-cli --list-devices, not the software Vulkan device.
set -euo pipefail
cd "$(dirname "$0")/.."
cli="${1:?Pass GPU-enabled sd-cli}"
model="${2:?Pass verified publisher FP16 checkpoint}"
backend="${3:?Pass verified NVIDIA Vulkan backend name}"
mkdir -p dist/image-evaluation
for attention in off on; do
 for subject in bird rowlet; do
  if [[ "$subject" == bird ]]; then
   prompt='a tropical bird sitting on a branch of a tree'
   negative=''
  else
   prompt='pixel art sprite sheet, two views of the same small round owl monster, front view on left, back view on right, large circular facial disk, oak leaf bow tie, moss green wings, Kanto regional Rowlet from Viridian Forest, dark outlines, simple color clusters, white background, full body, wide margins'
   negative='text, labels, watermark, scenery, cropped, photograph'
  fi
  name="gpu-${subject}-fa-${attention}"
  /usr/bin/time -v "$cli" -m "$model" --backend "$backend" --params-backend "$backend" \
   -p "$prompt" -n "$negative" --flash-attn "$attention" \
   --width 512 --height 512 --steps 25 --seed 42 --threads 2 \
   -o "$PWD/dist/image-evaluation/$name.png" > "dist/image-evaluation/$name.log" 2>&1
 done
done
