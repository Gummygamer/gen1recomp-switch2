#!/usr/bin/env python3
"""Reproducible pose-specific regional pair; no automatic quality approval."""
import argparse,hashlib,json,subprocess
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('cli');p.add_argument('model');p.add_argument('backend');a=p.parse_args()
root=Path(__file__).resolve().parent.parent
spec=json.loads((root/'offline/regional-candidate.json').read_text())
for file,manifest in [(Path(a.model),root/'offline/dreamshaper-base.json'),(root/'models/pksp768_V2-1.safetensors',root/'offline/replacement-lora.json')]:
 with file.open('rb') as f:assert hashlib.file_digest(f,'sha256').hexdigest()==json.loads(manifest.read_text())['sha256']
out=root/'dist/regional-candidate';out.mkdir(exist_ok=True)
for view in ['front','back']:
 prompt=spec['shared']+', '+spec[view]+' <lora:pksp768_V2-1:0.9>'
 negative=spec['negative']+(', '+spec['back_negative'] if view=='back' else '')
 args=[a.cli,'-m',a.model,'--lora-model-dir',str(root/'models'),'--backend',a.backend,'--params-backend',a.backend,'--flash-attn','on','--vae-tiling','-p',prompt,'-n',negative,'--width','768','--height','768','--steps','25','--seed','42','--clip-skip','1','--sampling-method','dpm++2m','--scheduler','karras','--cfg-scale','7','--threads','2','-o',str(out/(view+'.png'))]
 (out/(view+'-command.json')).write_text(json.dumps(args,indent=2)+'\n')
 with (out/(view+'.log')).open('w') as log:subprocess.run(['/usr/bin/time','-v',*args],stdout=log,stderr=subprocess.STDOUT,check=True)
