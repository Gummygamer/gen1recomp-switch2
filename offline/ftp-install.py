#!/usr/bin/env python3
"""Install staged card files on the console over its FTP server (OunceShell).

The console joins the ns2jb offline hotspot (laptop 10.77.22.1, console
usually 10.77.22.202) and serves its SD card on port 1337, anonymous.
Each file is sent as <name>.uploading, its size is read back, and only then
renamed over the old file, so an interrupted upload never leaves a partial
NRO or game.love in place. Files whose size and SHA-256 already match a local
record (.ftp-installed.json next to this script's staging root) are skipped.

  python3 offline/ftp-install.py [--host 10.77.22.202] [--port 1337] PATH...
PATH is relative to dist/sd (e.g. switch/gen1recomp/gen1recomp.nro).
"""
import argparse
import ftplib
import hashlib
import json
import pathlib
import posixpath

ROOT = pathlib.Path(__file__).resolve().parents[1] / "dist/sd"
RECORD = ROOT.parent / ".ftp-installed.json"


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(8 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def ensure_dirs(ftp, directory):
    built = ""
    for part in directory.strip("/").split("/"):
        built += "/" + part
        try:
            ftp.mkd(built)
        except ftplib.error_perm:
            pass  # already there


def remote_size(ftp, path):
    try:
        return ftp.size(path)
    except ftplib.error_perm:
        ftp.voidcmd("TYPE I")
        return ftp.size(path)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--host", default="10.77.22.202")
    p.add_argument("--port", type=int, default=1337)
    p.add_argument("--force", action="store_true", help="upload even if recorded as installed")
    p.add_argument("paths", nargs="+")
    a = p.parse_args()
    record = json.loads(RECORD.read_text()) if RECORD.exists() else {}
    ftp = ftplib.FTP()
    ftp.connect(a.host, a.port, timeout=30)
    ftp.login()
    ftp.voidcmd("TYPE I")
    # The FTP root must be the SD card root: the runtime is already installed
    # there. Otherwise uploads would build a second tree the console never reads.
    try:
        remote_size(ftp, "/switch/gen1recomp/gen1recomp.nro")
    except ftplib.error_perm as e:
        raise SystemExit(f"/switch/gen1recomp/gen1recomp.nro not found over FTP ({e}); "
                         f"the FTP root is not the SD card root. Nothing was uploaded.\n"
                         f"Top level: {ftp.nlst('/')}")
    for rel in a.paths:
        local = ROOT / rel
        digest, size = sha256(local), local.stat().st_size
        remote = "/" + rel
        if not a.force and record.get(rel) == digest:
            try:
                if remote_size(ftp, remote) == size:
                    print("unchanged", rel)
                    continue
            except ftplib.error_perm:
                pass
        ensure_dirs(ftp, posixpath.dirname(remote))
        staging = remote + ".uploading"
        with open(local, "rb") as f:
            ftp.storbinary(f"STOR {staging}", f, blocksize=1 << 20)
        got = remote_size(ftp, staging)
        if got != size:
            raise SystemExit(f"{rel}: uploaded {got} of {size} bytes; old file left in place")
        # Rename over the old file first, so a refusal leaves it in place; only
        # if the server will not replace on rename, delete it and rename again.
        try:
            ftp.rename(staging, remote)
        except ftplib.error_perm:
            try:
                ftp.delete(remote)
            except ftplib.error_perm:
                pass  # first install
            try:
                ftp.rename(staging, remote)
            except ftplib.error_perm as e:
                raise SystemExit(f"{rel}: rename refused ({e}); the new file is at {staging} "
                                 f"and the old one was removed: rename it by hand")
        if remote_size(ftp, remote) != size:
            raise SystemExit(f"{rel}: size check after rename failed")
        record[rel] = digest
        RECORD.write_text(json.dumps(record, indent=2) + "\n")
        print("installed", rel, f"{size} bytes")
    ftp.quit()


if __name__ == "__main__":
    main()
