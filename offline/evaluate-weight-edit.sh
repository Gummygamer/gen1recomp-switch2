#!/usr/bin/env bash
# Fixed comparison: same prompts/seeds/settings, only text encoder delta differs.
set -euo pipefail
cd "$(dirname "$0")/.."
cli="${1:?Pass sd-cli}"
model="$(realpath "${2:?Pass DreamShaper8 checkpoint}")"
backend="${3:?Pass Vulkan backend}"
out="$PWD/dist/weight-edit"
mkdir -p "$out"
python3 - "$model" <<'PY'
import hashlib,json,sys
from pathlib import Path
assert hashlib.file_digest(open(sys.argv[1],'rb'),'sha256').hexdigest()==json.loads(Path('offline/dreamshaper-base.json').read_text())['sha256']
PY
# New output per experiment; never overwrite an existing edited checkpoint.
python3 offline/weight-edit.py models/pksp768_V2-1.safetensors "$out/no-text-encoder.safetensors" > "$out/edit-manifest.json"
for seed in 42 123; do
 for variant in original no-text-encoder; do
  if [[ "$variant" == original ]]; then
   dir="$PWD/models"; stem=pksp768_V2-1
  else
   dir="$out"; stem=no-text-encoder
  fi
  for view in front back; do
   pose='front view'
   [[ "$view" == back ]] && pose='backside, rear view, facing away'
   prompt="rowlet, gen5, $pose, round brown owl, green leaf bow tie, pixel art, single pokemon, white background <lora:$stem:0.9>"
   /usr/bin/time -v "$cli" -m "$model" --lora-model-dir "$dir" \
    --backend "$backend" --params-backend "$backend" --flash-attn off \
    -p "$prompt" -n 'text, watermark, grid, multiple creatures, scenery, cropped, nudity' \
    --width 512 --height 512 --steps 25 --seed "$seed" --clip-skip 2 --threads 2 \
    -o "$out/$variant-$seed-$view.png" > "$out/$variant-$seed-$view.log" 2>&1
  done
 done
done
