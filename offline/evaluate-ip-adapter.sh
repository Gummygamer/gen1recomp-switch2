#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
cli="${1:?sd-cli}"; base="${2:?base}"; vision="${3:?vision}"; adapter="${4:?adapter}"; backend="${5:?backend}"
out="$PWD/dist/ip-adapter-evaluation"
mkdir -p "$out"
python3 - "$base" "$vision" "$adapter" <<'PY'
import hashlib,json,sys
from pathlib import Path
files=json.loads(Path('offline/ip-adapter-models.json').read_text())['files']
expected=[json.loads(Path('offline/dreamshaper-base.json').read_text())['sha256'],files[0]['sha256'],files[1]['sha256']]
for path,want in zip(sys.argv[1:],expected):
 with open(path,'rb') as f: assert hashlib.file_digest(f,'sha256').hexdigest()==want
PY
for strength in 0.4 0.7; do
 /usr/bin/time -v "$cli" -m "$base" --clip_vision "$vision" --ip-adapter "$adapter" \
  --ip-adapter-image "$PWD/dist/weight-edit/original-42-front.png" --ip-adapter-strength "$strength" \
  --lora-model-dir "$PWD/models" --backend "$backend" --params-backend "$backend" --flash-attn off \
  -p 'rowlet, gen5, backside, rear view, facing away, round brown owl, pixel art, single pokemon, white background <lora:pksp768_V2-1:0.9>' \
  -n 'front view, text, watermark, grid, multiple creatures, scenery, cropped, nudity' \
  --width 512 --height 512 --steps 25 --seed 42 --clip-skip 2 --threads 2 \
  -o "$out/rear-42-$strength.png" > "$out/rear-42-$strength.log" 2>&1
done
