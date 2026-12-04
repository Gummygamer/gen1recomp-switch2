#!/usr/bin/env python3
"""Text and sprite models for the Switch 2 port, served from this PC.

The console reaches this gateway over the offline hotspot (laptop at
10.77.22.1). The NRO's ns2text/ns2image modules (offline/native_remote.cpp)
are thin clients for it, so the Fakemon and NPC chat mods and Rillwright keep
the same Lua API they had with on-device models.

Behind the gateway, on loopback only:
  * Dory 1.0 4B through the Dory llama.cpp fork's llama-server (CUDA)
  * the sprite model through stable-diffusion.cpp's sd-server (CUDA)
Both are started here and stopped with the gateway.

Wire protocol (HTTP/1.1, one request per connection):
  GET  /health -> 200 "text <name>\\nimage <name>\\n" (a line only when that model is up)
  POST /text   JSON {prompt, grammar?, max_tokens, temperature, top_p, seed}
               -> 200, then frames: "P <n>\\n" + n bytes per piece,
                  ending "E 0\\n" (done) or "X <n>\\n" + n bytes of error
  POST /image  u32le JSON length, JSON {prompt, negative, seed, canvas,
               strength, steps, cfg, sampler}, then canvas*canvas*3 RGB bytes
               -> 200 with canvas*canvas*3 RGB bytes
  Errors before a 200 come back as 4xx/5xx with a plain-text message.

No authentication: the gateway answers only loopback and the hotspot subnet.
"""
import argparse
import base64
import io
import ipaddress
import json
import os
import shutil
import signal
import struct
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from PIL import Image

EXTERNAL = "/run/media/darabat/24f15d44-9691-4cf4-8b52-bc03f1e3693f"
DEFAULTS = {
    "llama_server": f"{EXTERNAL}/src/llama.cpp-dory/build/bin/llama-server",
    "text_model": f"{EXTERNAL}/models/dory/NVIDIA-Nemotron-Labs-Dory1.0-4B-Q5_K_M.gguf",
    "sd_server": f"{EXTERNAL}/ns2-sprite-work/sd-src/build-cuda/bin/sd-server",
    "image_model": f"{EXTERNAL}/ns2-sprite-work/form-sprites-q8_0.gguf",
}
TEXT_PORT, IMAGE_PORT = 18080, 18081
ALLOWED = [ipaddress.ip_network("127.0.0.0/8"), ipaddress.ip_network("10.77.22.0/24")]
SAMPLERS = {"lcm": "LCM", "euler_a": "Euler a", "euler": "Euler", "dpm++2m": "DPM++ 2M"}


def log(*parts):
    print(time.strftime("%H:%M:%S"), *parts, flush=True)


class Backend:
    """A loopback model server started and watched by the gateway."""

    def __init__(self, name, port, argv, health):
        self.name, self.port, self.argv, self.health = name, port, argv, health
        self.proc = None
        self.lock = threading.Lock()  # one request at a time, as on the console

    def start(self, logdir):
        out = open(os.path.join(logdir, f"{self.name}.log"), "ab")
        log("starting", self.name, ":", " ".join(self.argv))
        self.proc = subprocess.Popen(self.argv, stdout=out, stderr=subprocess.STDOUT,
                                     start_new_session=True)

    def up(self):
        if not self.proc or self.proc.poll() is not None:
            return False
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{self.port}{self.health}", timeout=2) as r:
                return r.status == 200
        except (OSError, urllib.error.URLError):
            return False

    def wait(self, seconds):
        end = time.time() + seconds
        while time.time() < end:
            if self.up():
                log(self.name, "ready")
                return True
            if self.proc.poll() is not None:
                break
            time.sleep(1)
        log(self.name, "did not come up; see its log")
        return False

    def stop(self):
        if self.proc and self.proc.poll() is None:
            os.killpg(self.proc.pid, signal.SIGTERM)
            try:
                self.proc.wait(10)
            except subprocess.TimeoutExpired:
                os.killpg(self.proc.pid, signal.SIGKILL)


def post_json(port, path, body, timeout):
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", json.dumps(body).encode(),
                                 {"Content-Type": "application/json"})
    return urllib.request.urlopen(req, timeout=timeout)


class Gateway(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    text = image = None  # Backends, set in main()

    def log_message(self, fmt, *args):
        log(self.client_address[0], fmt % args)

    def allowed(self):
        peer = ipaddress.ip_address(self.client_address[0])
        if any(peer in net for net in ALLOWED):
            return True
        self.fail(403, "not on the hotspot")
        return False

    def fail(self, code, message):
        body = message.encode("utf-8", "replace")
        self.send_response(code)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def body(self, limit):
        n = int(self.headers.get("Content-Length") or -1)
        if n < 0 or n > limit:
            raise ValueError("missing or oversized body")
        data = self.rfile.read(n)
        if len(data) != n:
            raise ValueError("short body")
        return data

    def do_GET(self):
        if not self.allowed():
            return
        if self.path != "/health":
            return self.fail(404, "unknown path")
        lines = ""
        if self.text.up():
            lines += "text dory-4b-cuda\n"
        if self.image.up():
            lines += "image form-sprites-cuda\n"
        body = lines.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if not self.allowed():
            return
        try:
            if self.path == "/text":
                return self.handle_text()
            if self.path == "/image":
                return self.handle_image()
            self.fail(404, "unknown path")
        except (ValueError, KeyError, TypeError, json.JSONDecodeError) as e:
            self.fail(400, f"bad request: {e}")
        except (BrokenPipeError, ConnectionResetError):
            log(self.client_address[0], "client went away")

    def handle_text(self):
        req = json.loads(self.body(200_000).decode("utf-8", "replace"))
        prompt = req["prompt"]
        if not isinstance(prompt, str) or not prompt:
            raise ValueError("prompt")
        body = {
            "prompt": prompt,
            "n_predict": int(req.get("max_tokens", 256)),
            "temperature": float(req.get("temperature", 0.7)),
            "top_p": float(req.get("top_p", 0.9)),
            "seed": int(req.get("seed", 0)),
            # The console's sampling chain (native_text.cpp): penalties, top-k 40, top-p, temperature.
            "top_k": 40, "min_p": 0.0, "repeat_penalty": 1.1, "repeat_last_n": 64,
            "samplers": ["penalties", "top_k", "top_p", "temperature"],
            "cache_prompt": False, "stream": True,
        }
        if req.get("grammar"):
            body["grammar"] = req["grammar"]
        if not self.text.up():
            return self.fail(503, "Dory is not running on the PC")
        with self.text.lock:
            started = time.time()
            try:
                upstream = post_json(TEXT_PORT, "/completion", body, 300)
            except urllib.error.HTTPError as e:
                return self.fail(502, "Dory: " + e.read().decode("utf-8", "replace")[:500])
            except OSError as e:
                return self.fail(502, f"Dory: {e}")
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Connection", "close")
            self.end_headers()
            produced, error = 0, None
            try:
                with upstream:
                    for raw in upstream:
                        line = raw.strip()
                        if not line.startswith(b"data:"):
                            continue
                        event = json.loads(line[5:])
                        if "error" in event:
                            error = str(event["error"].get("message", event["error"]))
                            break
                        piece = event.get("content", "").encode("utf-8")
                        if piece:
                            produced += 1
                            self.wfile.write(b"P %d\n" % len(piece) + piece)
                            self.wfile.flush()
                        if event.get("stop"):
                            break
            except (OSError, ValueError) as e:
                if isinstance(e, (BrokenPipeError, ConnectionResetError)):
                    raise
                error = f"Dory stream: {e}"
            if error:
                msg = error.encode("utf-8", "replace")
                self.wfile.write(b"X %d\n" % len(msg) + msg)
            else:
                self.wfile.write(b"E 0\n")
            log(f"text: {produced} pieces in {time.time() - started:.1f}s", error or "")

    def handle_image(self):
        data = self.body(4 << 20)
        (n,) = struct.unpack_from("<I", data)
        req = json.loads(data[4:4 + n].decode("utf-8", "replace"))
        rgb = data[4 + n:]
        size = int(req["canvas"])
        if size not in (256, 384, 512, 768) or len(rgb) != size * size * 3:
            raise ValueError("init image must be canvas*canvas RGB")
        png = io.BytesIO()
        Image.frombytes("RGB", (size, size), rgb).save(png, "PNG")
        body = {
            "prompt": req["prompt"], "negative_prompt": req.get("negative") or "",
            "init_images": [base64.b64encode(png.getvalue()).decode()],
            "denoising_strength": float(req["strength"]), "seed": int(req["seed"]),
            "steps": int(req["steps"]), "cfg_scale": float(req["cfg"]),
            "sampler_name": SAMPLERS.get(req.get("sampler", "lcm"), "LCM"),
            "width": size, "height": size, "batch_size": 1,
        }
        if not self.image.up():
            return self.fail(503, "Sprite model is not running on the PC")
        with self.image.lock:
            started = time.time()
            try:
                with post_json(IMAGE_PORT, "/sdapi/v1/img2img", body, 300) as r:
                    result = json.loads(r.read())
            except urllib.error.HTTPError as e:
                return self.fail(502, "sd-server: " + e.read().decode("utf-8", "replace")[:500])
            except OSError as e:
                return self.fail(502, f"sd-server: {e}")
        images = result.get("images") or []
        if len(images) != 1:
            return self.fail(502, "sd-server returned no image")
        out = Image.open(io.BytesIO(base64.b64decode(images[0]))).convert("RGB")
        if out.size != (size, size):
            out = out.resize((size, size), Image.LANCZOS)
        pixels = out.tobytes()
        log(f"image: {size}px {body['steps']} steps {body['sampler_name']} in {time.time() - started:.1f}s")
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(pixels)))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(pixels)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--host", default="0.0.0.0", help="listen address (peers are still limited to the hotspot)")
    p.add_argument("--port", type=int, default=8765)
    for key, value in DEFAULTS.items():
        p.add_argument("--" + key.replace("_", "-"), default=value)
    p.add_argument("--loops", type=int, default=1,
                   help="Dory loop count (1: the mods' evaluated setting, offline/llm-evaluation.json)")
    # 4096 as on the console (native_text.cpp): the mods and Rillwright fit
    # prompt + reply in it, and the VRAM it saves keeps the sprite model fast.
    p.add_argument("--ctx", type=int, default=4096)
    p.add_argument("--image-args", default="",
                   help="extra sd-server arguments, e.g. a LoRA directory for a non-merged recipe")
    p.add_argument("--no-image", action="store_true")
    p.add_argument("--no-text", action="store_true")
    p.add_argument("--logdir", default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "logs"))
    a = p.parse_args()
    os.makedirs(a.logdir, exist_ok=True)
    needed = ([] if a.no_text else [a.llama_server, a.text_model]) + \
        ([] if a.no_image else [a.sd_server, a.image_model])
    for path in needed:
        if not os.path.exists(path):
            sys.exit(f"missing: {path}")

    Gateway.text = Backend("dory", TEXT_PORT, [
        a.llama_server, "-m", a.text_model, "--host", "127.0.0.1", "--port", str(TEXT_PORT),
        "-c", str(a.ctx), "-ngl", "99", "-fa", "on", "-np", "1", "--no-webui",
        "--override-kv", f"dory.num_loops=int:{a.loops}"], "/health")
    Gateway.image = Backend("sprites", IMAGE_PORT, [
        a.sd_server, "-m", a.image_model, "--listen-ip", "127.0.0.1", "--listen-port", str(IMAGE_PORT),
        "--flash-attn", "on",
        # Weights resident on the GPU: by default sd-server keeps them in RAM and
        # streams them to the GPU every step (about 1 s per step on this laptop).
        "--backend", "CUDA0", "--params-backend", "CUDA0", "--eager-load", *a.image_args.split()], "/sdapi/v1/sd-models")
    backends = ([] if a.no_text else [Gateway.text]) + ([] if a.no_image else [Gateway.image])
    try:
        for b in backends:
            b.start(a.logdir)
            b.wait(180)
        server = ThreadingHTTPServer((a.host, a.port), Gateway)
        server.daemon_threads = True
        log(f"gateway on {a.host}:{a.port}; console config: sdmc:/switch/gen1recomp/ai-server.txt"
            f" = 10.77.22.1:{a.port}")
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        for b in backends:
            b.stop()


if __name__ == "__main__":
    main()
