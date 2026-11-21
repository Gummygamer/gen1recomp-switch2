#!/usr/bin/env bash
# CPU-only host evaluation; this does not establish console performance.
set -euo pipefail
cd "$(dirname "$0")/.."
cli="${1:?Pass built sd-cli path}"
python3 offline/verify-model.py
mkdir -p dist/image-evaluation
/usr/bin/time -v "$cli" -m "$PWD/models/bk-sdm-tiny-q4_0.gguf" \
 -p 'pixel art sprite sheet, two views of the same small round owl monster, front view on left, back view on right, large circular facial disk, oak leaf bow tie, moss green wings, Kanto regional Rowlet from Viridian Forest, dark outlines, simple color clusters, white background, full body, wide margins' \
 -n 'text, labels, watermark, scenery, cropped, photograph' \
 --width 512 --height 512 --steps 20 --seed 42 --threads 2 \
 -o "$PWD/dist/image-evaluation/rowlet.png" > dist/image-evaluation/rowlet.log 2>&1
