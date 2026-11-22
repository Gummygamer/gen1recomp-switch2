#!/usr/bin/env bash
# Test this actual replacement; do not use the unavailable LoRA's trigger words.
set -euo pipefail
cd "$(dirname "$0")/.."
cli="${1:?Pass GPU sd-cli}"
model="$(realpath "${2:?Pass verified DreamShaper8 checkpoint}")"
backend="${3:?Pass NVIDIA Vulkan backend name}"
lora="$PWD/models/pksp768_V2-1.safetensors"
[[ -s "$model" && -s "$lora" ]]
python3 - "$model" "$lora" <<'VERIFY'
import hashlib,json,sys
from pathlib import Path
for path,manifest in zip(sys.argv[1:],['dreamshaper-base.json','replacement-lora.json']):
 spec=json.loads((Path('offline')/manifest).read_text())
 h=hashlib.sha256()
 with open(path,'rb') as f:
  for block in iter(lambda:f.read(1048576),b''):h.update(block)
 if h.hexdigest()!=spec['sha256']:
  raise SystemExit('Checkpoint hash mismatch: '+path)
VERIFY
mkdir -p dist/replacement-lora
sha256sum "$model" "$lora" > dist/replacement-lora/input-hashes.txt
for strength in 0 0.9; do
 for view in front back; do
  prompt="pokemon, Rowlet, cute round owl, brown feathers, white face, green leaf bow tie, $view view, full body, single creature, pixel art, isolated on white background"
  if [[ "$strength" != 0 ]]; then prompt+=' <lora:pksp768_V2-1:0.9>'; fi
  name="rowlet-${view}-${strength}"
  /usr/bin/time -v "$cli" -m "$model" --lora-model-dir "$PWD/models" \
   --backend "$backend" --params-backend "$backend" --flash-attn off \
   -p "$prompt" -n 'text, watermark, grid, multiple creatures, scenery, cropped, nudity' \
   --width 512 --height 512 --steps 25 --seed 42 --clip-skip 1 --threads 2 \
   -o "$PWD/dist/replacement-lora/$name.png" > "dist/replacement-lora/$name.log" 2>&1
 done
done
