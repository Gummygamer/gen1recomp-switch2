#!/usr/bin/env python3
"""Host-only helper for the evaluator: convert raw RGB/RGBA bytes <-> PNG."""
import sys
from PIL import Image
mode, src, dst = sys.argv[1], sys.argv[2], sys.argv[3]
if mode == 'topng':
    w, h, fmt = int(sys.argv[4]), int(sys.argv[5]), sys.argv[6]
    Image.frombytes(fmt, (w, h), open(src, 'rb').read()).save(dst)
else:
    open(dst, 'wb').write(Image.open(src).convert('RGB').tobytes())
