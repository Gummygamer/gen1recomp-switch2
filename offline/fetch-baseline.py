#!/usr/bin/env python3
"""Fetch pinned publisher FP16 weights into a caller-selected scratch directory."""
import hashlib
import json
import sys
import urllib.request
from pathlib import Path
revision='0364108e53b7f7f4d2585e817a0b7a83dc261cfa'
files={
 'vae':('vae/diffusion_pytorch_model.fp16.safetensors',167335342,'4fbcf0ebe55a0984f5a5e00d8c4521d52359af7229bb4d81890039d2aa16dd7c'),
 'unet':('unet/diffusion_pytorch_model.fp16.safetensors',646813304,'b844aff8b5994067e8ea495131e60212cf7dd945a02b683c3a7dce955ea44407'),
 'clip':('text_encoder/model.fp16.safetensors',246144864,'77795e2023adcf39bc29a884661950380bd093cf0750a966d473d1718dc9ef4e')}
root=Path(sys.argv[1]);root.mkdir(parents=True,exist_ok=True)
for name,(remote,size,digest) in files.items():
 target=root/(name+'.safetensors')
 source=target if target.exists() else target.with_suffix('.part')
 if source!=target:
  url=f'https://huggingface.co/nota-ai/bk-sdm-tiny/resolve/{revision}/{remote}'
  with urllib.request.urlopen(url,timeout=60) as response,source.open('wb') as out:
   while block:=response.read(1024*1024):out.write(block)
 h=hashlib.sha256()
 with source.open('rb') as f:
  for block in iter(lambda:f.read(1024*1024),b''):h.update(block)
 if source.stat().st_size!=size or h.hexdigest()!=digest:
  raise SystemExit(f'{name}: checkpoint verification failed')
 if source!=target:source.rename(target)
 print('Verified',name,flush=True)
(root/'provenance.json').write_text(json.dumps({'repository':'nota-ai/bk-sdm-tiny','revision':revision,'files':files},indent=2)+'\n')
