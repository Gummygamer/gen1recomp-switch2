#!/usr/bin/env python3
"""Build the SD payload, keeping game data and user ROMs out of source control."""
import argparse
import hashlib
import json
import pathlib
import shutil
import struct
import subprocess
import zipfile

from prepare import ROOT, SOURCES

def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def package(rom_zip=None):
    for name, (_, pin) in SOURCES.items():
        actual = subprocess.check_output(["git", "-C", str(ROOT / name), "rev-parse", "HEAD"], text=True).strip()
        if actual != pin:
            raise ValueError(f"unexpected {name} source: {actual}")
    nro = ROOT / "dist/gen1recomp.nro"
    header = nro.read_bytes()[:128]
    assert header[16:20] == b"NRO0", "not an NRO"
    assert struct.unpack_from("<I", header, 24)[0] <= nro.stat().st_size
    linkmap = (ROOT / "build/runtime.map").read_text()
    assert "/libounce/lib/libounce.a" in linkmap
    assert "/switch2/lib/libouncevk-gl.a" in linkmap
    assert "/libnx/lib/" not in linkmap, "Switch 1 runtime linked"
    assert "/switch/lib/libEGL.a" not in linkmap, "Switch 1 graphics linked"

    dest = ROOT / "dist/sd/switch/gen1recomp"
    dest.mkdir(parents=True, exist_ok=True)
    shutil.copy2(nro, dest / "gen1recomp.nro")
    love = dest / "game.love"
    subprocess.run(["bash", str(ROOT / "game/scripts/pack_love.sh"),
                    "--output", str(love), "--listing", str(ROOT / "dist/love-listing.txt")], check=True)
    # Rebuild rather than append duplicate main.lua entries (PhysFS readers
    # disagree on which duplicate wins).
    temp = love.with_suffix(".tmp")
    with zipfile.ZipFile(love) as src, zipfile.ZipFile(temp, "w", zipfile.ZIP_DEFLATED) as out:
        for entry in src.infolist():
            content = src.read(entry)
            if entry.filename == "main.lua":
                content += b'\nrequire("switch2").install()\n'
            out.writestr(entry, content)
        out.write(ROOT / "switch2.lua", "switch2.lua")
        for path in sorted((ROOT / "voxel").rglob("*")):
            rel = path.relative_to(ROOT / "voxel")
            if path.is_file() and not any(p.startswith(".") for p in rel.parts):
                out.write(path, "mods/voxel_frlg/" + rel.as_posix())
        out.writestr("build-info.json", json.dumps({
            "version": "Switch2-local-0.1", "gitCommitFull": SOURCES["game"][1],
            "target": "Switch2-libounce", "voxelCommit": SOURCES["voxel"][1],
        }, indent=2))
    temp.replace(love)
    with zipfile.ZipFile(love) as z:
        assert z.testzip() is None
        names = z.namelist()
        assert len(names) == len(set(names)), "duplicate archive entries"
        assert "mods/voxel_frlg/manifest.json" in names
        assert not any(n.lower().endswith((".gba", ".gb", ".gbc", ".sav")) for n in names)
    # Use loose game.love (runtime still marks it fused), so the existing NX
    # identity resolves to this folder/pokemon-love2d without a romfs rebuild.
    inbox = dest / "pokemon-love2d/imports"
    inbox.mkdir(parents=True, exist_ok=True)
    if rom_zip:
        with zipfile.ZipFile(rom_zip) as z:
            candidates = [i for i in z.infolist() if i.filename.lower().endswith(".gba")]
            if len(candidates) != 1 or candidates[0].file_size != 16777216:
                raise ValueError("expected one 16 MiB LeafGreen ROM")
            rom = z.read(candidates[0])
        digest = hashlib.sha1(rom).hexdigest()
        if digest != "7862c67bdecbe21d1d69ce082ce34327e1c6ed5e":
            raise ValueError(f"unexpected LeafGreen 1.1 hash: {digest}")
        (inbox / "leafgreen-1.1.gba").write_bytes(rom)
    # The installer copies only files on this explicit list, never existing saves.
    files = [p for p in (ROOT / "dist/sd").rglob("*") if p.is_file()]
    manifest = {p.relative_to(ROOT / "dist/sd").as_posix(): sha256(p) for p in sorted(files)}
    (ROOT / "dist/install-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"Verified {len(manifest)} files ready at {dest}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--leafgreen-zip", type=pathlib.Path)
    package(parser.parse_args().leafgreen_zip)
