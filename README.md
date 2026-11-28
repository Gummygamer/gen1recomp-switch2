# Gen1Recomp + Voxel FRLG for Switch 2

Local native port of Gummygamer's `dev` fork, with the separate Voxel FRLG
0.3.3 mod. This builds LÖVE from source against **libounce and OunceVK**;
it does not repackage the original Switch NRO. The exact source revisions
are pinned in `prepare.py`. Nothing is pushed upstream.

## Status

The native AArch64 NRO builds and its linker map confirms libounce and
OunceVK, with no original libnx or Switch EGL archive. Eight upstream
host-side test suites pass (1,492 assertions), covering console input,
display, imports, network gating and Gen 3 mod APIs. The generated Bend
installer policy passes its four laws and all eight Boolean cases.

**Console execution, audio, frame pacing and voxel rendering remain unverified.**
The startup diagnostic exercises shader compilation, offscreen rendering,
depth rejection and pixel readback, then compiles the real voxel shader.
Those results are produced on hardware, not asserted from a successful build.
A failed diagnostic is logged and the game's existing fallback remains in use.

The user's LeafGreen US 1.1 ROM matches the engine's supported SHA-1
`7862c67bdecbe21d1d69ce082ce34327e1c6ed5e`. It is staged separately from the
game archive and is never committed. No existing saves are changed.

## Build

From the repository root, using the existing Switch 2 development image:

```sh
python3 ports/gen1recomp/prepare.py
docker run --rm --user "$(id -u):$(id -g)" \
  -v "$PWD/ports/gen1recomp:/src" -w /src \
  ns2-ounce-devkit:local bash build-runtime.sh
python3 ports/gen1recomp/package.py \
  --leafgreen-zip 'Pokemon - Leaf Green Version (U) (V1.1).zip'
```

Omit `--leafgreen-zip` to build without importing a new ROM. The ignored
`dist/sd/` directory is a staging area; its existing files are retained.
The runtime patch anchors relative paths to the NRO's directory and sends
stdout/stderr to `switch2-runtime.log`. It retains NX platform detection,
controller support, import inbox and the upstream gate against self-updating
to an incompatible original Switch build. LuaJIT runs in interpreter mode,
as in love-nx; no executable-memory/JIT assumptions are introduced.

To regenerate and check the installer policy:

```sh
~/.bend/bin/bend ports/gen1recomp/PROOF.bend --verdict
~/.bend/bin/bend ports/gen1recomp/Policy.bend -o ports/gen1recomp/policy.mjs
```

These laws concern the three input predicates of the write decision. They
are not a proof of MTP, the filesystem, graphics driver or game correctness.

## Install through Android

```sh
node ports/gen1recomp/install.mjs \
  'mtp://SAMSUNG_SAMSUNG_Android_RX8R30BF6SZ/Cartão SD'
```

The installer checks all source hashes first, copies to `.uploading` files,
reads them back, then renames them to publish and checks their presence.
It uses bounded direct MTP operations to avoid GVFS/FUSE reads hanging after a rename. Identical
existing files are skipped. Different existing files and interrupted upload
files cause a stop rather than replacement. It writes only these paths:

```
switch/gen1recomp/gen1recomp.nro
switch/gen1recomp/game.love
switch/gen1recomp/pokemon-love2d/imports/leafgreen-1.1.gba
```

Once the phone has safely unmounted the card, insert it in the console and
open **Gen1Recomp Switch 2** from hbmenu. Select **LeafGreen** and **Scan again**
if it has not detected the ROM automatically. Allow the first import to finish.
The mod is bundled; enable **Voxel Overworld (FireRed / LeafGreen)** in MODS
if disabled, then scroll down the main **OPTIONS** list to **VOXEL** and set
it to **35**. **TIME** is also on the main list; **TILT** is inside **EXTRAS**
and should be off. Enabling the mod alone leaves the voxel level at OFF.
The mod defaults and existing option choices are preserved.

For problems, retrieve `switch/gen1recomp/switch2-runtime.log` before another
launch replaces it. No SmileBASIC bootstrap change is required.

## On-device AI (experimental, LeafGreen)

A separate build links two local models into the NRO, with no network:

- **Qwen3.5 0.8B** (Q4_K_M) writes Fakemon (names, Gen 3 types, stats, moves,
  dex text) and answers NPC chat, on the CPU. It replaced NVIDIA Nemotron
  Labs Dory 1.0 4B: Dory's first request on the Switch 2 GPU ended in a system
  error, and on the CPU it was too slow to finish a creature.
- **A merged DreamShaper 8 + pixel-sprite + LCM model** draws each creature's
  front and back battle sprites on the GPU through OunceVK (CPU fallback), using the real ROM sprites of a
  model-chosen "body double" as the pose reference.

Each map's last Fakemon is a Kanto regional form or a past/future paradox
form of a species the text model picks. The map the player is on is generated first, and
a map borrows creatures already made for other maps as soon as it is entered,
so its wild encounters are Fakemon before its own pair is ready. Decision rules
(model residency, artwork source, text route, sprite publishing, GPU/CPU
choice and fallback, GPU work per submission against OunceVK's 1000 ms channel
timeout, Fakemon queue order and borrowing) are Bend laws in
`offline/LAWS.bend`, proved in `offline/PROOF.bend`, and compiled into the
tables the code calls.

GPU use is recorded per build in `switch/gen1recomp/models/gpu-state`. A GPU
fault, or three GPU attempts that never finished, switch that build to the
CPU; a new build tries the GPU again. `models/form-sprites.cpu-only` still
forces the sprite model onto the CPU by hand. The text model never uses the
GPU in this build (`NS2_TEXT_GPU=0` in `native_text.cpp`).

```sh
node offline/build-policy.mjs            # prove laws, regenerate tables
# offline/build-native.sh (IMAGE_GPU=1), offline/build-native-text.sh,
# offline/build-linked.sh, then:
python3 package.py --local-ai <nro> --image-model <form-sprites-q8_0.gguf> \
  --text-model <Qwen3.5-0.8B-Q4_K_M.gguf>
```

The installer then also writes `switch/gen1recomp/models/` (about 5.5 GB).
Nothing of this has run on Switch 2 hardware yet; see `offline/STATUS.txt`.

Upstream sources and licenses:
- https://github.com/Gummygamer/gen1recomp (LICENSE.MD)
- https://github.com/Gummygamer/gen1recomp-voxel-frlg (LICENSE)
- https://github.com/retronx-team/love-nx (repo/love/license.txt and bundled libraries)
- https://github.com/ouncebrew/ounce-devkit
