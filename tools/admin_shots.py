#!/usr/bin/env python3
"""Pictures of the admin page (M25), to look at: the page is only done once someone has.

  tools/admin_shots.py [--out DIR] [--url http://127.0.0.1:48080]

Drives a headless Firefox over Marionette, Firefox's own remote protocol (length-prefixed JSON over
TCP, so this needs nothing but the standard library), against the service on Compose
(tools/compose.sh up). It signs in with the dev admin key from deploy/compose/.env, starts a test
server and bans an account so the tables have something in them, and shoots each tab at desktop
and phone widths.

Firefox runs with a throwaway profile under .tools/ (a snap Firefox may only use the home folder),
never the user's own, and is closed after.
"""
import argparse
import base64
import json
import os
import shutil
import socket
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PORT = 28283


class Marionette:
    def __init__(self, port: int):
        self.sock = socket.create_connection(("127.0.0.1", port), timeout=30)
        self.n = 0
        self._read()  # the server's hello

    def _read(self):
        size = b""
        while not size.endswith(b":"):
            size += self.sock.recv(1)
        want = int(size[:-1])
        data = b""
        while len(data) < want:
            data += self.sock.recv(want - len(data))
        return json.loads(data)

    def call(self, name: str, params: dict | None = None):
        self.n += 1
        body = json.dumps([0, self.n, name, params or {}]).encode()
        self.sock.sendall(str(len(body)).encode() + b":" + body)
        _, _, error, result = self._read()
        if error:
            raise RuntimeError(f"{name}: {error.get('message', error)}")
        return result

    def js(self, script: str, *args):
        return self.call("WebDriver:ExecuteScript", {"script": script, "args": list(args)}).get("value")

    def wait(self, script: str, timeout: float = 10.0):
        end = time.time() + timeout
        while time.time() < end:
            if self.js(script):
                return
            time.sleep(0.2)
        raise TimeoutError(script)

    def shot(self, path: Path):
        data = self.call("WebDriver:TakeScreenshot", {"full": True})["value"]
        path.write_bytes(base64.b64decode(data))
        print(f"   {path}")


def api(url: str, token: str, method: str, path: str, body=None):
    req = urllib.request.Request(url + path, data=None if body is None else json.dumps(body).encode(), method=method)
    req.add_header("content-type", "application/json")
    if token:
        req.add_header("authorization", f"Bearer {token}")
    with urllib.request.urlopen(req) as res:
        text = res.read().decode()
    return json.loads(text) if text else None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.environ.get("OUT", "/tmp/qsj-admin-shots"))
    ap.add_argument("--url", default="http://127.0.0.1:48080")
    args = ap.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    env = dict(l.split("=", 1) for l in (ROOT / "deploy/compose/.env").read_text().splitlines() if "=" in l and not l.startswith("#"))
    key = env["QSJ_ADMIN_DEV_KEY"].strip()

    # Something in every table.
    token = api(args.url, "", "POST", "/v1/admin/dev-token", {"key": key})["token"]
    for sid, name in (("76561190000000011", "Ann"), ("76561190000000012", "Bo of the Long Name, Knight Errant")):
        api(args.url, "", "POST", "/v1/auth/steam", {"ticket": f"fake:{sid}:{name}", "build": api(args.url, "", "GET", "/v1/status")["build"]})
    live = api(args.url, token, "POST", "/v1/admin/servers", {"accounts": ["76561190000000011", "76561190000000012"], "mode": "ranked"})
    try:
        api(args.url, token, "POST", "/v1/admin/bans", {"steam_id": "76561190000000013", "reason": "Shown in the admin page's pictures"})
    except urllib.error.HTTPError:
        pass  # banned by an earlier run

    profile = ROOT / ".tools" / "admin-shots-profile"
    shutil.rmtree(profile, ignore_errors=True)
    profile.mkdir(parents=True)
    (profile / "user.js").write_text("\n".join([
        f'user_pref("marionette.port", {PORT});',
        'user_pref("browser.shell.checkDefaultBrowser", false);',
        'user_pref("datareporting.policy.dataSubmissionEnabled", false);',
        'user_pref("toolkit.telemetry.reportingpolicy.firstRun", false);',
        'user_pref("browser.aboutwelcome.enabled", false);',
        'user_pref("ui.systemUsesDarkTheme", 0);',
    ]))
    ff = subprocess.Popen(["firefox", "--headless", "--marionette", "--no-remote", "--profile", str(profile)],
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        for _ in range(100):
            try:
                m = Marionette(PORT)
                break
            except OSError:
                time.sleep(0.2)
        else:
            print("Firefox's Marionette never answered", file=sys.stderr)
            return 1
        m.call("WebDriver:NewSession", {"capabilities": {}})
        print(f"== admin page pictures in {out}")

        def size(w, h):
            m.call("WebDriver:SetWindowRect", {"width": w, "height": h})

        size(1280, 900)
        m.call("WebDriver:Navigate", {"url": args.url + "/admin/"})
        m.wait("return !document.getElementById('signin').hidden")
        m.shot(out / "01-signin.png")
        m.js("document.getElementById('dev-key').value = arguments[0]; document.getElementById('dev-form').requestSubmit();", key)
        m.wait("return !document.getElementById('main').hidden && document.querySelectorAll('#servers-table tbody tr').length > 0")
        time.sleep(0.5)
        m.shot(out / "02-servers.png")
        m.js("document.getElementById('start-accounts').querySelectorAll('input')[0].value='76561190000000011';"
             "document.getElementById('start-accounts').querySelectorAll('input')[1].value='76561190000000012';"
             "document.getElementById('start-form').requestSubmit();")
        m.wait("return document.querySelectorAll('#start-out .ticket').length == 2")
        m.shot(out / "03-started.png")
        for tab, ready in (("players", "#players-table tbody tr"), ("bans", "#bans-table tbody tr"),
                           ("queues", "#queues .queue"), ("audit", "#audit-table tbody tr")):
            m.js(f"document.querySelector('#tabs [data-tab={tab}]').click()")
            m.wait(f"return document.querySelectorAll('{ready}').length > 0")
            time.sleep(0.3)
            m.shot(out / f"04-{tab}.png")
            if tab == "players":
                m.js("document.querySelector('#players-table tbody a').click()")
                m.wait("return document.querySelector('#detail .card') !== null")
                time.sleep(0.3)
                m.shot(out / "05-player.png")
                m.js("document.getElementById('recent-matches').click()")
                m.wait("return document.querySelector('#detail table a') !== null")
                m.js("[...document.querySelectorAll('#detail table a')].find(a => a.textContent === arguments[0]).click()", live["match"])
                m.wait("return document.querySelector('#detail pre') !== null || document.querySelector('#detail h3').textContent.includes(arguments[0])", 10)
                time.sleep(0.3)
                m.shot(out / "06-match.png")
        size(390, 844)
        m.js("document.querySelector('#tabs [data-tab=servers]').click()")
        time.sleep(0.8)
        # Firefox will not make a window narrower than about 450 px; what matters is that the page
        # never scrolls sideways at whatever width it gets.
        inner, scroll = m.js("return [window.innerWidth, document.documentElement.scrollWidth]")
        print(f"   phone: {inner} px wide, the page {scroll} px {'(fits)' if scroll <= inner else '(SCROLLS SIDEWAYS)'}")
        m.shot(out / "07-servers-phone.png")
        m.js("document.querySelector('#tabs [data-tab=queues]').click()")
        time.sleep(0.5)
        m.shot(out / "08-queues-phone.png")
        m.call("WebDriver:DeleteSession")
    finally:
        ff.terminate()
        try:
            ff.wait(10)
        except subprocess.TimeoutExpired:
            ff.kill()
        shutil.rmtree(profile, ignore_errors=True)
        try:
            api(args.url, token, "DELETE", f"/v1/admin/servers/{live['match']}")
        except Exception:  # noqa: BLE001 - tidy-up only
            pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
