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
    h = hashlib.sha256()
    with open(path, "rb") as f:  # streamed: model files are several GB
        for chunk in iter(lambda: f.read(8 << 20), b""):
            h.update(chunk)
    return h.hexdigest()

# On-device models for --local-ai (see offline/local-models.json).
MODELS = {
    "form-sprites-q8_0.gguf": "f1acc41317b3355152cde4c8a6fb83eb0b6500808fbd0d701856c3e8f3ce8154",
    "qwen3.5-0.8b-q4_k_m.gguf": "bd258782e35f7f458f8aced1adc053e6e92e89bc735ba3be89d38a06121dc517",
}
# Mods bundled with the local-AI build: committed checkouts of these repos.
LOCAL_AI_MODS = {"fakemon": "nvidia_fakemon", "npc-chat": "nim_npc_chat"}

def committed(name):
    repo = ROOT / name
    if subprocess.check_output(["git", "-C", str(repo), "status", "--porcelain"], text=True).strip():
        raise ValueError(f"{name} has uncommitted changes")
    return subprocess.check_output(["git", "-C", str(repo), "rev-parse", "HEAD"], text=True).strip()

# --remote-ai: the models run on the PC (offline/ai-server/ns2ai.py) and the
# console reaches them over the offline hotspot; the card gets no model files.
REMOTE_SERVER = "10.77.22.1:8765"

def package(rom_zip=None, local_ai=None, remote_ai=None):
    for name, (_, pin) in SOURCES.items():
        actual = subprocess.check_output(["git", "-C", str(ROOT / name), "rev-parse", "HEAD"], text=True).strip()
        # love-nx may carry this port's runtime patches committed on top of the pin.
        on_pin = actual == pin or (name == "love-nx" and subprocess.run(
            ["git", "-C", str(ROOT / name), "merge-base", "--is-ancestor", pin, actual]).returncode == 0)
        if not on_pin:
            raise ValueError(f"unexpected {name} source: {actual}")
    nro = remote_ai or (local_ai["nro"] if local_ai else ROOT / "dist/gen1recomp.nro")
    header = nro.read_bytes()[:128]
    assert header[16:20] == b"NRO0", "not an NRO"
    assert struct.unpack_from("<I", header, 24)[0] <= nro.stat().st_size
    linkmap = (ROOT / ("build/runtime-remote.map" if remote_ai else "build/runtime.map")).read_text()
    assert "/libounce/lib/libounce.a" in linkmap
    assert "/switch2/lib/libouncevk-gl.a" in linkmap
    assert "/libnx/lib/" not in linkmap, "Switch 1 runtime linked"
    assert "/switch/lib/libEGL.a" not in linkmap, "Switch 1 graphics linked"
    if local_ai:
        assert "libllama.a" in linkmap and "libstable-diffusion.a" in linkmap, "local AI not linked"
        assert "libggml-vulkan.a" in linkmap, "GPU backend not linked"
    if remote_ai:
        assert "native_remote.cpp" in linkmap, "remote AI client not linked"
        assert "libllama.a" not in linkmap and "libstable-diffusion.a" not in linkmap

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
        info = {
            "version": "Switch2-local-0.1", "gitCommitFull": SOURCES["game"][1],
            "target": "Switch2-libounce", "voxelCommit": SOURCES["voxel"][1],
        }
        if local_ai or remote_ai:
            for name, mod in LOCAL_AI_MODS.items():
                info[mod + "Commit"] = committed(name)
                for path in sorted((ROOT / name).rglob("*")):
                    rel = path.relative_to(ROOT / name)
                    if path.is_file() and not any(p.startswith(".") or p == "tests" for p in rel.parts):
                        out.write(path, f"mods/{mod}/" + rel.as_posix())
            if local_ai:
                info["localModels"] = MODELS
            else:
                info["aiServer"] = REMOTE_SERVER
        out.writestr("build-info.json", json.dumps(info, indent=2))
    temp.replace(love)
    with zipfile.ZipFile(love) as z:
        assert z.testzip() is None
        names = z.namelist()
        assert len(names) == len(set(names)), "duplicate archive entries"
        assert "mods/voxel_frlg/manifest.json" in names
        if local_ai or remote_ai:
            assert "mods/nvidia_fakemon/local_llm.lua" in names and "mods/nim_npc_chat/text_route.lua" in names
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
    if local_ai:
        # Staged as links: the models stay where they are (several GB); the
        # manifest records their verified hashes and the installer streams them.
        models = dest / "models"
        models.mkdir(exist_ok=True)
        for name, expected in MODELS.items():
            source = local_ai[name]
            if sha256(source) != expected:
                raise ValueError(f"unexpected model file: {source}")
            link = models / name
            if link.is_symlink() or link.exists():
                link.unlink()
            link.symlink_to(source.resolve())
    if remote_ai:
        (dest / "ai-server.txt").write_text(REMOTE_SERVER + "\n")
    # The installer copies only files on this explicit list, never existing saves.
    files = [p for p in (ROOT / "dist/sd").rglob("*") if p.is_file()]
    if not local_ai:
        files = [p for p in files if "models" not in p.relative_to(ROOT / "dist/sd").parts]
    manifest = {p.relative_to(ROOT / "dist/sd").as_posix(): sha256(p) for p in sorted(files)}
    (ROOT / "dist/install-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"Verified {len(manifest)} files ready at {dest}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--leafgreen-zip", type=pathlib.Path)
    parser.add_argument("--local-ai", type=pathlib.Path, metavar="NRO",
                        help="NRO from offline/build-linked.sh (image + text models linked)")
    parser.add_argument("--remote-ai", type=pathlib.Path, metavar="NRO",
                        help="NRO from offline/build-remote.sh (models on the PC, ns2ai.py)")
    parser.add_argument("--image-model", type=pathlib.Path, help="form-sprites-q8_0.gguf")
    parser.add_argument("--text-model", type=pathlib.Path, help="Qwen3.5 0.8B Q4_K_M GGUF")
    args = parser.parse_args()
    local_ai = None
    if args.local_ai:
        if not (args.image_model and args.text_model):
            parser.error("--local-ai needs --image-model and --text-model")
        local_ai = {"nro": args.local_ai, "form-sprites-q8_0.gguf": args.image_model,
                    "qwen3.5-0.8b-q4_k_m.gguf": args.text_model}
    if args.remote_ai and local_ai:
        parser.error("choose --local-ai or --remote-ai")
    package(args.leafgreen_zip, local_ai, args.remote_ai)
