#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
cli="${1:?sd-cli}"; base="${2:?DreamShaper8}"; backend="${3:?backend}"
out="$PWD/dist/trained-resolution"
mkdir -p "$out"
for species in rowlet froakie; do
 for view in front back; do
  pose=''; [[ "$view" == back ]] && pose=', backside'
  /usr/bin/time -v "$cli" -m "$base" --lora-model-dir "$PWD/models" \
   --backend "$backend" --params-backend "$backend" --flash-attn on --vae-tiling \
   -p "$species, gen5$pose, pixel art, white background <lora:pksp768_V2-1:1>" \
   -n 'text, watermark, multiple creatures, scenery' \
   --width 768 --height 768 --steps 25 --seed 42 --clip-skip 2 --threads 2 \
   -o "$out/$species-$view.png" > "$out/$species-$view.log" 2>&1
 done
done
