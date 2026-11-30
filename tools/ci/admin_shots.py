"""Screenshots of the companion server's status page, with invented data (web.yml).

    python3 -I -B tools/ci/admin_shots.py SERVER_BINARY OUT_DIR

Starts a stand-in media server (the two calls the companion's sign-in check makes, with
invented people), then the companion server on loopback with an empty data folder, signs
a household's invented devices in, signs one of them out, and runs web/shots/admin.mjs
(Playwright). Standard library only.
"""

import json
import os
import re
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SERVER_ID = "0123456789abcdef0123456789abcdef"
PEOPLE = {"mara": ("a" * 32, "Mara"), "jun": ("b" * 32, "Jun")}
DEVICES = [
    ("mara", "Mara's phone", "android"),
    ("mara", "Living room TV", "android-tv"),
    ("mara", "Study computer", "linux"),
    ("jun", "Jun's tablet", "android"),
    ("jun", "Kitchen browser", "web"),
    ("jun", "Old phone", "android"),
]


class MediaServer(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?")[0]
        token = re.search(r'Token="?stand-in-(\w+)', " ".join(self.headers.values()))
        if path == "/System/Info/Public":
            body = {"Id": SERVER_ID, "ServerName": "Stand-in", "Version": "10.11.0",
                    "ProductName": "Jellyfin Server", "StartupWizardCompleted": True}
        elif path == "/Users/Me" and token and token.group(1) in PEOPLE:
            user_id, name = PEOPLE[token.group(1)]
            body = {"Id": user_id, "Name": name, "ServerId": SERVER_ID,
                    "HasPassword": True, "Configuration": {}, "Policy": {}}
        else:
            self.send_error(404)
            return
        data = json.dumps(body).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        print("media server:", *args[1:2], self.path.split("?")[0], file=sys.stderr)


def call(url, body=None, headers=None, method=None):
    request = urllib.request.Request(
        url, data=None if body is None else json.dumps(body).encode(),
        headers={"Content-Type": "application/json", **(headers or {})}, method=method)
    with urllib.request.urlopen(request, timeout=20) as reply:
        return reply.read()


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    binary, out = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
    os.makedirs(out, exist_ok=True)
    root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    media = ThreadingHTTPServer(("127.0.0.1", 0), MediaServer)
    threading.Thread(target=media.serve_forever, daemon=True).start()
    with tempfile.TemporaryDirectory() as data:
        env = dict(os.environ,
                   ENCORE_MEDIA_URLS=f"http://127.0.0.1:{media.server_port}",
                   ENCORE_SERVER_BIND="127.0.0.1:8097", ENCORE_DATA_DIR=data,
                   ENCORE_SERVER_NAME="Home", ENCORE_DISCOVERY="off",
                   ENCORE_ONLINE_LYRICS="off")
        server = subprocess.Popen([binary], env=env)
        try:
            url = "http://127.0.0.1:8097"
            for _ in range(100):
                try:
                    call(f"{url}/health")
                    break
                except OSError:
                    if server.poll() is not None:
                        sys.exit("the companion server stopped")
                    time.sleep(0.2)
            ids = []
            for number, (person, name, platform) in enumerate(DEVICES, 1):
                reply = call(f"{url}/auth/exchange", {
                    "server_id": SERVER_ID, "media_token": f"stand-in-{person}",
                    "device_id": f"demo-device-{number}", "device_name": name,
                    "platform": platform})
                # The server's own ID for the device, which its status page uses.
                ids.append(json.loads(reply)["device_id"])
            key = subprocess.run([binary, "admin-key"], env=env, check=True,
                                 capture_output=True, text=True).stdout.strip()
            owner = {"X-Encore-Admin-Key": key}
            call(f"{url}/admin/devices/{ids[-1]}/sign-out",
                 headers=owner, method="POST")
            subprocess.run(["node", os.path.join(root, "web", "shots", "admin.mjs"),
                            url, key, out], check=True)
        finally:
            server.terminate()
            server.wait(timeout=20)
            media.shutdown()


if __name__ == "__main__":
    main()
