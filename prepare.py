#!/usr/bin/env python3
"""Fetch pinned sources and apply the local native runtime patch."""
import pathlib
import subprocess

ROOT = pathlib.Path(__file__).resolve().parent
SOURCES = {
    "love-nx": ("retronx-team/love-nx", "289e646a3ea439568796580665215a58044bb498"),
    "game": ("Gummygamer/gen1recomp", "5ab47d5f3d700171a186cbff05c42017388d53d4"),
    "voxel": ("Gummygamer/gen1recomp-voxel-frlg", "6161e146ac920acaa920c12d106cd47b8b77cb89"),
}

def prepare():
    for name, (repo, commit) in SOURCES.items():
        dest = ROOT / name
        if not dest.exists():
            subprocess.run(["git", "init", str(dest)], check=True)
            subprocess.run(["git", "-C", str(dest), "fetch", "--depth=1",
                            f"https://github.com/{repo}.git", commit], check=True)
            subprocess.run(["git", "-C", str(dest), "checkout", "--detach", "FETCH_HEAD"], check=True)
        actual = subprocess.check_output(["git", "-C", str(dest), "rev-parse", "HEAD"], text=True).strip()
        if actual != commit:
            raise SystemExit(f"{dest}: expected {commit}, found {actual}; refusing to overwrite")
    command = ["git", "-C", str(ROOT / "love-nx"), "apply", "--ignore-space-change"]
    patch = str(ROOT / "runtime.patch")
    if subprocess.run(command + ["--reverse", "--check", patch], capture_output=True).returncode:
        subprocess.run(command + ["--check", patch], check=True)
        subprocess.run(command + [patch], check=True)
    print("Pinned sources and native runtime patch ready")

if __name__ == "__main__":
    prepare()
