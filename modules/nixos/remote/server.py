# hub-remote: the phone control page for the agent hub (modules/nixos/remote/default.nix).
#
# Reachable over Tailscale only (firewall). It can do exactly what the actions below
# allow, through the `agent` CLI and polkit-allowed systemctl verbs; nothing else.
# Browser-side protection: Host header allowlist (DNS rebinding), and every POST needs a
# custom header plus a matching Origin, which a cross-site page cannot send (CSRF).
import json
import os
import re
import subprocess
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

PORT = int(os.environ["HUB_REMOTE_PORT"])
NAME = os.environ["HUB_REMOTE_NAME"].lower()
PAGE = Path(os.environ["HUB_REMOTE_PAGE"]).read_bytes()
OLLAMA = "http://127.0.0.1:11434"

VM_NAME = re.compile(r"[a-z][a-z0-9-]{0,11}")
MODEL = re.compile(r"[A-Za-z0-9._:/-]{1,200}")
IPV4 = re.compile(r"\d{1,3}(\.\d{1,3}){3}")


def run(*cmd, timeout=60):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return 124, "", "timed out"
    return p.returncode, p.stdout.strip(), p.stderr.strip()


def unit_state(unit):
    _, out, _ = run("systemctl", "is-active", unit, timeout=10)
    return out.splitlines()[0] if out else "unknown"


def ollama(path, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(OLLAMA + path, data=data, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def loaded_models():
    return [
        {"name": m["name"], "vram": m.get("size_vram", 0), "until": m.get("expires_at")}
        for m in ollama("/api/ps").get("models", [])
    ]


def power():
    out = {"ac": None, "battery": None, "charging": None}
    for d in Path("/sys/class/power_supply").glob("*"):
        try:
            kind = (d / "type").read_text().strip()
            if kind == "Mains":
                out["ac"] = (d / "online").read_text().strip() == "1"
            elif kind == "Battery" and out["battery"] is None:
                out["battery"] = int((d / "capacity").read_text())
                out["charging"] = (d / "status").read_text().strip() == "Charging"
        except (OSError, ValueError):
            pass
    return out


def status():
    _, out, err = run("agent", "status", "--json", timeout=15)
    try:
        s = json.loads(out)
    except ValueError:
        s = {"ok": False, "error": err or "agent status failed", "vms": []}
    s["webui"] = unit_state("open-webui.service")
    s["awake"] = unit_state("hub-awake.service")
    s["comfyui"] = unit_state("comfyui.service")
    s["power"] = power()
    s["loaded"], s["models"] = [], []
    if s.get("ollama") == "active":
        try:
            s["loaded"] = loaded_models()
            s["models"] = sorted(m["name"] for m in ollama("/api/tags").get("models", []))
        except (OSError, ValueError, KeyError) as e:
            s["ollamaError"] = str(e)
    return s


def act(action, target):
    """Returns (exit code, message), or None when the request is not an allowed action."""
    if action in ("start", "stop", "restart") and VM_NAME.fullmatch(target):
        code, out, err = run("agent", action, target)  # `agent` checks the registry
        return code, err or out
    if action == "ollama" and target in ("start", "stop"):
        code, out, err = run("agent", "ollama", target)
        return code, err or out
    if action == "webui" and target in ("start", "stop"):
        code, out, err = run("systemctl", target, "open-webui.service")
        return code, err or out
    if action == "awake" and target in ("on", "off"):
        verb = "start" if target == "on" else "stop"
        code, out, err = run("systemctl", verb, "hub-awake.service")
        return code, err or out
    if action == "comfyui" and target == "stop":  # frees its VRAM; the next image restarts it
        code, out, err = run("systemctl", "stop", "comfyui-proxy.service", "comfyui.service")
        return code, err or out
    if action == "unload" and MODEL.fullmatch(target):
        if target not in {m["name"] for m in loaded_models()}:
            return 1, f"{target} is not loaded"
        ollama("/api/generate", {"model": target, "keep_alive": 0})
        return 0, f"{target} unloaded"
    return None


def host_ok(header):
    host = (header or "").strip().lower()
    if host.startswith("["):  # [ipv6]:port
        host = host[1:].split("]", 1)[0]
        return bool(host)
    host = host.rsplit(":", 1)[0]
    return (
        host in (NAME, "localhost")
        or (host.startswith(NAME + ".") and host.endswith(".ts.net"))  # MagicDNS full name
        or bool(IPV4.fullmatch(host))
    )


class Handler(BaseHTTPRequestHandler):
    server_version = "hub-remote"
    sys_version = ""

    def log_message(self, fmt, *args):
        print(f"{self.address_string()} {fmt % args}", flush=True)

    def send(self, code, body, ctype="application/json"):
        if not isinstance(body, bytes):
            body = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header(
            "Content-Security-Policy",
            "default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; frame-ancestors 'none'",
        )
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if not host_ok(self.headers.get("Host")):
            return self.send(421, {"error": "unknown host"})
        if self.path == "/":
            return self.send(200, PAGE, "text/html; charset=utf-8")
        if self.path == "/api/status":
            return self.send(200, status())
        return self.send(404, {"error": "not found"})

    def do_POST(self):
        host = self.headers.get("Host")
        if not host_ok(host):
            return self.send(421, {"error": "unknown host"})
        origin = self.headers.get("Origin")
        # Behind `tailscale serve` the Host may be rewritten, so the Origin is checked on its own.
        if self.headers.get("X-Hub-Request") != "1" or (origin and not host_ok(urlsplit(origin).netloc)):
            return self.send(403, {"error": "forbidden"})
        if self.path != "/api/action":
            return self.send(404, {"error": "not found"})
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= 4096:
                raise ValueError
            req = json.loads(self.rfile.read(length))
            action, target = str(req["action"]), str(req["target"])
        except (ValueError, KeyError, TypeError):
            return self.send(400, {"error": "bad request"})
        try:
            result = act(action, target)
        except (OSError, ValueError) as e:
            return self.send(502, {"ok": False, "output": str(e)})
        if result is None:
            return self.send(400, {"error": "action not allowed"})
        code, out = result
        return self.send(200, {"ok": code == 0, "output": out})


if __name__ == "__main__":
    # Loopback only: `tailscale serve` publishes it on the tailnet.
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    server.daemon_threads = True
    server.serve_forever()
