#!/usr/bin/env python3
"""Publish the downloaded candidate locally only after exact size/hash checks."""
import hashlib
import json
from pathlib import Path
root = Path(__file__).resolve().parent
spec = json.loads((root / 'model-candidate.json').read_text())
target = root.parent / 'models' / spec['local_file']
source = target if target.exists() else target.with_suffix(target.suffix + '.part')
if source.stat().st_size != spec['bytes']:
    raise SystemExit('Model size mismatch; leaving download unpublished')
hash_value = hashlib.sha256()
with source.open('rb') as f:
    if f.read(4) != b'GGUF':
        raise SystemExit('Model is not GGUF')
    f.seek(0)
    for block in iter(lambda: f.read(1024 * 1024), b''):
        hash_value.update(block)
if hash_value.hexdigest() != spec['sha256']:
    raise SystemExit('Model checksum mismatch; leaving download unpublished')
if source != target:
    source.rename(target)
print('Candidate bytes verified; inference quality is not yet verified:', target)
