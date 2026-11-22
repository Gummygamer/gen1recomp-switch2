#!/usr/bin/env bash
# GPU evaluation only. Requires actual compatible Pony Diffusion V3 + LoRA.
set -euo pipefail
cd "$(dirname "$0")/.."
cli="${1:?Pass GPU-enabled sd-cli}"
model="$(realpath "${2:?Pass compatible Pony V3 checkpoint}")"
lora="$(realpath "${3:?Pass pokemonSpriteLoraFor_v10.safetensors}")"
backend="${4:?Pass verified NVIDIA Vulkan backend name}"
[[ -s "$model" && -s "$lora" ]]
name="$(basename "$lora" .safetensors)"
[[ "$name" =~ ^[a-zA-Z0-9_-]+$ ]] || { echo 'LoRA filename must contain only letters, digits, underscores or hyphens'; exit 1; }
mkdir -p dist/lora-evaluation
sha256sum "$model" "$lora" > dist/lora-evaluation/input-hashes.txt
for strength in 0 0.8 1; do
 for view in frontsprite backsprite; do
  prompt="safe, pokemon, $view, Rowlet, round owl, white facial disk, brown feathers, green wings, oak leaf bow tie, full body, single creature, isolated on white background"
  if [[ "$strength" != 0 ]]; then prompt+=" <lora:$name:$strength>"; fi
  run="${view}-${strength}"
  /usr/bin/time -v "$cli" -m "$model" --lora-model-dir "$(dirname "$lora")" \
   --backend "$backend" --params-backend "$backend" --flash-attn off \
   -p "$prompt" -n 'text, watermark, grid, multiple creatures, scenery, cropped, nudity' \
   --width 512 --height 512 --steps 25 --seed 42 --clip-skip 2 --threads 2 \
   -o "$PWD/dist/lora-evaluation/$run.png" > "dist/lora-evaluation/$run.log" 2>&1
 done
done
