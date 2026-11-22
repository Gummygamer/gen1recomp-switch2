#!/usr/bin/env bash
# Local SD1.5 image-to-image baseline. This is not IP-Adapter conditioning.
set -euo pipefail
cd "$(dirname "$0")/.."
cli="${1:?Pass sd-cli}"
model="$(realpath "${2:?Pass DreamShaper8 checkpoint}")"
backend="${3:?Pass Vulkan backend}"
out="$PWD/dist/reference-evaluation"
mkdir -p "$out"
python3 - "$model" <<'PY'
import hashlib,json,sys
from pathlib import Path
for path,manifest in [(Path(sys.argv[1]),'dreamshaper-base.json'),(Path('models/pksp768_V2-1.safetensors'),'replacement-lora.json')]:
 with path.open('rb') as f: actual=hashlib.file_digest(f,'sha256').hexdigest()
 assert actual==json.loads((Path('offline')/manifest).read_text())['sha256']
PY
for seed in 42 123; do
 ref="$PWD/dist/weight-edit/original-$seed-front.png"
 [[ -s "$ref" ]]
 sha256sum "$ref" > "$out/reference-$seed.sha256"
 for strength in 0.45 0.65 0.85; do
  /usr/bin/time -v "$cli" -m "$model" --lora-model-dir "$PWD/models" \
   --backend "$backend" --params-backend "$backend" --flash-attn off \
   -i "$ref" --strength "$strength" \
   -p 'rowlet, gen5, backside, rear view, facing away, round brown owl, green leaf bow tie, pixel art, single pokemon, white background <lora:pksp768_V2-1:0.9>' \
   -n 'front view, text, watermark, grid, multiple creatures, scenery, cropped, nudity' \
   --width 512 --height 512 --steps 25 --seed "$seed" --clip-skip 2 --threads 2 \
   -o "$out/rear-$seed-$strength.png" > "$out/rear-$seed-$strength.log" 2>&1
 done
done
