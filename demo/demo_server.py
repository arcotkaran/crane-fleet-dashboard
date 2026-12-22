#!/usr/bin/env python3
"""Simulated backend for the crane dashboard. It contacts no machine.

    python demo/demo_server.py

Serves the real app/dashboard.html and the same HTTP API as app/server.ps1, with
made-up readings. Start, stop and restart only change state in memory.
Python standard library only.
"""
import argparse
import csv
import json
import random
import re
import secrets
import threading
import time
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

APP = Path(__file__).resolve().parent.parent / "app"
SERVICES = ("plcd", "daqd")
TELEMETRY = ("gateway", "tsdb", "tsapi")
VERSIONS = {"plcd": "1.4.2", "daqd": "2.7.1", "telemetry": "5.0.3"}
# Scenarios, so every dashboard state is visible.
UNREACHABLE = "CRANE-W03"
HIGH_LOAD = "CRANE-S02"
SERVICE_DOWN = "CRANE-N02"
DISK_FILLING = "CRANE-W01"
VISION_DOWN = "CRANE-N04"
BANNER = ('<div style="padding:8px 32px;background:#fab219;color:#0b0b0b;font-weight:600">'
          "Demo: simulated data. No real equipment is connected.</div>")


def load_cranes():
    with open(APP / "cranes.csv", newline="", encoding="utf-8") as f:
        return [{"name": r[0], "group": r[1], "host": r[2], "vision": r[3] if len(r) > 3 else ""}
                for r in csv.reader(f) if r]


class Fleet:
    def __init__(self, speed=1.0):
        self.cranes = {c["name"]: c for c in load_cranes()}
        self.speed = speed
        self.stopped = {(SERVICE_DOWN, "daqd"), (VISION_DOWN, "detector")}
        self.random = random.Random(7)

    def wait(self, seconds):
        time.sleep(seconds * self.speed)

    def ping(self, name):
        if name == UNREACHABLE:
            return {"sent": 4, "received": 0, "avg_ms": None}
        return {"sent": 4, "received": 4, "avg_ms": self.random.randint(1, 9)}

    def ping_all(self):
        self.wait(1.5)
        return {**{name: self.ping(name) for name in self.cranes}, "_": 0}

    def service(self, crane, name):
        down = (crane, name) in self.stopped
        state = "inactive (dead)" if down else "active (running)"
        return {"name": name, "exit_code": 3 if down else 0,
                "output": f"[demo] {name}.service\n   Active: {state}\n"}

    @staticmethod
    def usage(total_mb, percent):
        return {"total_mb": total_mb, "used_mb": round(total_mb * percent / 100), "percent": round(percent, 1)}

    def check(self, name, sweep):
        self.wait(0.5)
        ping = None if sweep else self.ping(name)
        if name == UNREACHABLE:
            return {"ping": ping, "status": {"connected": False, "error_code": "network"}}
        busy = name == HIGH_LOAD
        rand = self.random.uniform
        return {"ping": ping, "status": {
            "connected": True,
            "cpu_percent": round(rand(78, 88) if busy else rand(8, 45), 1),
            "memory": self.usage(16000, rand(90, 95) if busy else rand(30, 62)),
            "disk": self.usage(120000, 83 if name == DISK_FILLING else rand(25, 60)),
            "versions": VERSIONS,
            "services": [self.service(name, s) for s in SERVICES],
            "telemetry": [self.service(name, s) for s in TELEMETRY],
        }}

    def vision(self, name):
        self.wait(0.4)
        ps, stats = [], []
        for container, cpu, mem in (("inference", "41.20%", "2.1GiB / 7.6GiB|27.6%"),
                                    ("detector", "18.75%", "1.2GiB / 7.6GiB|15.8%")):
            down = (name, container) in self.stopped
            ps.append(f"{container}_1|" + ("Exited (1) 2 hours ago" if down else "Up 3 days"))
            if not down:
                stats.append(f"{container}_1|{cpu}|{mem}")
        return {"connected": True, "docker_error": None, "ps": ps, "stats": stats}

    def act(self, name, service, action):
        """Returns None for anything outside the fixed list of actions."""
        crane = self.cranes.get(name)
        if not crane:
            return None
        if service in SERVICES and action in ("start", "stop"):
            self.wait(1)
            (self.stopped.add if action == "stop" else self.stopped.discard)((name, service))
        elif (service, action) == ("telemetry", "restart"):
            self.wait(3)
        elif (service, action) == ("vision", "restart") and crane["vision"]:
            self.wait(3)
            self.stopped -= {(name, "inference"), (name, "detector")}
        else:
            return None
        return {"ok": True, "exit_code": 0, "output": f"[demo] {service} {action} completed\n"}


class Handler(BaseHTTPRequestHandler):
    fleet = None
    token = ""
    lock = threading.Lock()  # one request at a time, like the real service

    def log_message(self, *args):
        pass

    def reply(self, code, body, content_type="application/json; charset=utf-8"):
        if not isinstance(body, bytes):
            body = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def allowed(self, need_token=True):
        port = self.server.server_address[1]
        if self.headers.get("Host") not in (f"127.0.0.1:{port}", f"localhost:{port}"):
            return False
        return not need_token or self.headers.get("X-Crane-Token") == self.token

    def do_GET(self):
        path, _, query = self.path.partition("?")
        if not self.allowed(need_token=path != "/"):
            return self.reply(403, {"error": "forbidden"})
        if path == "/":
            html = (APP / "dashboard.html").read_text(encoding="utf-8")
            html = html.replace("__CRANE_TOKEN__", self.token).replace("<body>", "<body>" + BANNER, 1)
            return self.reply(200, html.encode("utf-8"), "text/html; charset=utf-8")
        with self.lock:
            if path == "/api/cranes":
                return self.reply(200, list(self.fleet.cranes.values()))
            if path == "/api/ping-all":
                return self.reply(200, self.fleet.ping_all())
            match = re.fullmatch(r"/api/cranes/([^/]+)/(check|vision)", path)
            crane = self.fleet.cranes.get(match.group(1)) if match else None
            if crane and match.group(2) == "check":
                return self.reply(200, self.fleet.check(crane["name"], "sweep=1" in query.split("&")))
            if crane and crane["vision"]:
                return self.reply(200, self.fleet.vision(crane["name"]))
        self.reply(404, {"error": "not found"})

    def do_POST(self):
        if not self.allowed():
            return self.reply(403, {"error": "forbidden"})
        match = re.fullmatch(r"/api/cranes/([^/]+)/([^/]+)/([^/]+)", self.path)
        with self.lock:
            result = self.fleet.act(*match.groups()) if match else None
        self.reply(200 if result else 404, result or {"error": "not allowed"})


def make_server(port, speed=1.0):
    Handler.fleet = Fleet(speed)
    Handler.token = secrets.token_hex(16)
    return ThreadingHTTPServer(("127.0.0.1", port), Handler)


def main():
    parser = argparse.ArgumentParser(description="Crane dashboard demo (simulated data)")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--no-browser", action="store_true")
    args = parser.parse_args()
    server = make_server(args.port)
    url = f"http://127.0.0.1:{args.port}/"
    print(f"Crane dashboard DEMO: {url}\nPress Ctrl+C to stop.")
    if not args.no_browser:
        threading.Timer(0.5, webbrowser.open, [url]).start()
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
