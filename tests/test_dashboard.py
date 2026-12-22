"""Run from the repository root: python -m unittest discover tests

Covers the simulated backend's API and, where a POSIX shell is available, the real
remote-check.sh with sudo replaced by a stand-in. Contacts no other machine.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "demo"))
import demo_server as demo  # noqa: E402


class Api(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = demo.make_server(0, speed=0)
        cls.base = f"http://127.0.0.1:{cls.server.server_address[1]}"
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def call(self, path, method="GET", token=True, host=None):
        headers = {"X-Crane-Token": demo.Handler.token} if token else {}
        if host:
            headers["Host"] = host
        request = urllib.request.Request(self.base + path, method=method, headers=headers)
        try:
            with urllib.request.urlopen(request) as response:
                return response.status, response.read().decode()
        except urllib.error.HTTPError as error:
            with error:
                return error.code, error.read().decode()

    def test_page_receives_token(self):
        code, html = self.call("/", token=False)
        self.assertEqual(code, 200)
        self.assertNotIn("__CRANE_TOKEN__", html)

    def test_api_needs_token_and_local_host_header(self):
        self.assertEqual(self.call("/api/cranes", token=False)[0], 403)
        self.assertEqual(self.call("/api/cranes", host="evil.example")[0], 403)
        self.assertEqual(self.call("/", token=False, host="evil.example")[0], 403)

    def test_only_listed_actions_are_accepted(self):
        for path in ("plcd/restart", "sshd/stop", "telemetry/stop", "vision/stop"):
            self.assertEqual(self.call(f"/api/cranes/CRANE-N01/{path}", "POST")[0], 404, path)
        self.assertEqual(self.call("/api/cranes/NOPE/plcd/stop", "POST")[0], 404)
        self.assertEqual(self.call("/api/cranes/CRANE-S01/vision/restart", "POST")[0], 404)

    def test_stop_then_start(self):
        def exit_code():
            return json.loads(self.call("/api/cranes/CRANE-N01/check")[1])["status"]["services"][0]["exit_code"]
        self.assertEqual(self.call("/api/cranes/CRANE-N01/plcd/stop", "POST")[0], 200)
        self.assertEqual(exit_code(), 3)
        self.assertEqual(self.call("/api/cranes/CRANE-N01/plcd/start", "POST")[0], 200)
        self.assertEqual(exit_code(), 0)


SH = shutil.which("sh")


@unittest.skipUnless(SH and shutil.which("awk"), "needs a POSIX shell with /proc")
class RemoteCheck(unittest.TestCase):
    def test_prints_one_line_of_valid_json(self):
        with tempfile.TemporaryDirectory() as folder:
            # Stand-in for sudo: checks the password it was given, then plays a service status.
            fake = Path(folder) / "sudo"
            fake.write_text('#!/bin/sh\nIFS= read -r p\n[ "$p" = "pw" ] || { echo "incorrect password"; exit 1; }\n'
                            'echo "   Active: active (running) \\"quoted\\" back\\\\slash"\n', newline="\n")
            fake.chmod(0o755)
            env = {**os.environ, "PATH": folder + os.pathsep + os.environ["PATH"]}
            # The password arrives from Windows with a carriage return.
            run = subprocess.run([SH, str(ROOT / "app" / "remote-check.sh")], input=b"pw\r\n",
                                 capture_output=True, env=env, timeout=60)
        self.assertEqual(run.stdout.count(b"\n"), 1, run.stderr)
        result = json.loads(run.stdout)
        self.assertTrue(result["connected"])
        self.assertEqual([s["name"] for s in result["services"]], ["plcd", "daqd"])
        self.assertEqual([s["name"] for s in result["telemetry"]], ["gateway", "tsdb", "tsapi"])
        self.assertIn('"quoted" back\\slash', result["services"][0]["output"])
        self.assertTrue(all(s["exit_code"] == 0 for s in result["services"]))


if __name__ == "__main__":
    unittest.main()
