#!/usr/bin/env python3
"""Experimental gradient-free ablation, not a trained pose/identity repair.

Set text-encoder LoRA up matrices to zero: delta W = up @ down becomes
zero there, while every UNet tensor remains byte-identical. Never edit
original weights. Uses the pinned file's BF16 layout without dependencies.
"""
import argparse
import hashlib
import json
import struct
from pathlib import Path


def edit(source, output):
    raw = source.read_bytes()
    spec = json.loads(Path(__file__).with_name('replacement-lora.json').read_text())
    if hashlib.sha256(raw).hexdigest() != spec['sha256']:
        raise ValueError('Source LoRA hash mismatch')
    length = struct.unpack('<Q', raw[:8])[0]
    header = json.loads(raw[8:8 + length])
    payload = raw[8 + length:]
    changed = bytearray(payload)
    targets = []
    for name, tensor in header.items():
        if name == '__metadata__':
            continue
        start, end = tensor['data_offsets']
        if not 0 <= start <= end <= len(payload):
            raise ValueError('Invalid tensor offsets')
        if name.startswith('lora_te_') and name.endswith('.lora_up.weight'):
            if tensor['dtype'] != 'BF16':
                raise ValueError('Expected pinned BF16 weights')
            changed[start:end] = bytes(end - start)
            targets.append(name)
    if len(targets) != 72:
        raise ValueError('Unexpected text encoder layout')
    # Check actual bytes, not just the requested edit selector.
    for name, tensor in header.items():
        if name == '__metadata__':
            continue
        start, end = tensor['data_offsets']
        if name in targets:
            assert not any(changed[start:end])
        else:
            assert changed[start:end] == payload[start:end], name
    header['__metadata__'] = {
        'source_sha256': spec['sha256'],
        'experimental_edit': 'zero text encoder LoRA up weights; UNet unchanged',
        'approved_for_install': 'false',
    }
    encoded = json.dumps(header, separators=(',', ':')).encode()
    encoded += b' ' * (-len(encoded) % 8)
    result = struct.pack('<Q', len(encoded)) + encoded + changed
    # Exclusive create also prevents replacing the source via aliases/symlinks.
    with output.open('xb') as f:
        f.write(result)
    return {'source_sha256': spec['sha256'],
            'output_sha256': hashlib.sha256(result).hexdigest(),
            'zeroed_up_matrices': len(targets),
            'other_tensors_byte_identical': True}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    print(json.dumps(edit(args.source, args.output), indent=2))
