#!/usr/bin/env python3
"""The admin CLI for the Quickscope Jousting service (M25). Run it as tools/qsj_admin.sh.

  qsj_admin.sh [--env local|dev|prod] <command> [args]

  whoami                              who the service thinks you are
  servers                             live and recent matches, with their servers; orphans
  start STEAMID STEAMID [--mode ranked] [--wins N] [--seed N]
                                      start a test server; prints its tickets. --mode grand
                                      [--grade fair|county|royal|kings] starts a test Grand Tourney (M27)
  tickets MATCH                       fresh tickets for a live match
  stop MATCH                          stop a server (its match is void)
  sweep                               void dead matches, remove finished servers, now
  caps [MAX LIFETIME_SEC]             show, or set, the server caps
  queues                              the queues' switches
  queue NAME open|close [MESSAGE]     open or close one (casual, ranked, grand)
  waiting                             who is in the queues now, and every open accept prompt (M26)
  lobbies                             the Grand Tourney's lobbies now: who, ready, and their server (M27)
  bans                                recent bans
  ban STEAMID REASON...               ban an account
  unban STEAMID                       lift it
  players [QUERY]                     search by SteamID prefix or name
  player STEAMID                      one player: bans, matches, and their hidden rating (M26)
  matches [N]                         the last N matches
  match MATCH                         one match: players, the server's notes
  audit                               the last 100 admin actions

Where and who:
  local  Compose (tools/compose.sh): http://127.0.0.1:48080, a dev admin token bought with the
         key in deploy/compose/.env. Nothing leaves this machine.
  dev, prod  Azure: the service's URL and an Entra ID token both come from your `tools/az.sh
         login`. The token is for the admin app's "admin.api" scope; the service believes it only if
         your account holds the app's Admin role (deploy/terraform/shared assigns it).
  QSJ_URL overrides the URL.

Standard library only.
"""
import json
import os
import subprocess
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
AZ = str(ROOT / "tools" / "az.sh")


def die(msg: str, code: int = 1):
    print(msg, file=sys.stderr)
    sys.exit(code)


def az(*args: str) -> str:
    try:
        return subprocess.run([AZ, *args], check=True, capture_output=True, text=True).stdout.strip()
    except subprocess.CalledProcessError as e:
        die(f"az {' '.join(args[:3])} failed: {e.stderr.strip()}\nSigned in? tools/az.sh login")


def target(env: str) -> tuple[str, str]:
    """(url, bearer token) for an environment."""
    if env == "local":
        url = os.environ.get("QSJ_URL", f"http://127.0.0.1:{os.environ.get('QSJ_SERVICE_PORT', '48080')}")
        envfile = ROOT / "deploy" / "compose" / ".env"
        if not envfile.exists():
            die("No deploy/compose/.env: run tools/compose.sh up first.")
        key = next((l.split("=", 1)[1].strip() for l in envfile.read_text().splitlines() if l.startswith("QSJ_ADMIN_DEV_KEY=")), "")
        token = call(url, "", "POST", "/v1/admin/dev-token", {"key": key})["token"]
        return url, token
    # The environment's one app, whichever region it is in (dev's is in Central US).
    url = os.environ.get("QSJ_URL") or "https://" + az(
        "containerapp", "list", "-g", f"rg-qsj-{env}",
        "--query", "[0].properties.configuration.ingress.fqdn", "-o", "tsv")
    app_uri = f"api://qsj-{env}-admin"
    token = az("account", "get-access-token", "--scope", f"{app_uri}/admin.api", "--query", "accessToken", "-o", "tsv")
    return url, token


def call(url: str, token: str, method: str, path: str, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(url + path, data=data, method=method)
    req.add_header("content-type", "application/json")
    if token:
        req.add_header("authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(req, timeout=120) as res:
            text = res.read().decode()
    except urllib.error.HTTPError as e:
        text = e.read().decode()
        try:
            msg = json.loads(text).get("message", text)
        except ValueError:
            msg = text or e.reason
        die(f"{e.code}: {msg}" if msg else f"HTTP {e.code}")
    except urllib.error.URLError as e:
        die(f"Cannot reach {url}: {e.reason}")
    return json.loads(text) if text else None


def show(x):
    print(json.dumps(x, indent=2, ensure_ascii=False))


def table(rows: list[dict], cols: list[str]):
    if not rows:
        print("(none)")
        return
    cells = [[("" if r.get(c) is None else str(r.get(c))) for c in cols] for r in rows]
    width = [max(len(c), *(len(row[i]) for row in cells)) for i, c in enumerate(cols)]
    print("  ".join(c.ljust(width[i]) for i, c in enumerate(cols)))
    for row in cells:
        print("  ".join(v.ljust(width[i]) for i, v in enumerate(row)))


def short(ts):
    return ts[:19].replace("T", " ") if isinstance(ts, str) else ts


def main(argv: list[str]) -> int:
    env = "local"
    if argv[:1] == ["--env"]:
        if len(argv) < 2:
            die("--env local|dev|prod")
        env, argv = argv[1], argv[2:]
    if env not in ("local", "dev", "prod"):
        die("--env local|dev|prod")
    if not argv or argv[0] in ("-h", "--help", "help"):
        print(__doc__)
        return 0
    cmd, args = argv[0], argv[1:]
    url, token = target(env)
    get = lambda p: call(url, token, "GET", p)  # noqa: E731
    post = lambda p, b=None: call(url, token, "POST", p, b if b is not None else {})  # noqa: E731
    put = lambda p, b: call(url, token, "PUT", p, b)  # noqa: E731
    delete = lambda p: call(url, token, "DELETE", p)  # noqa: E731

    if cmd == "whoami":
        show(get("/v1/admin/whoami"))
    elif cmd == "servers":
        r = get("/v1/admin/servers")
        print(f"provisioner: {r['provisioner']}")
        table([dict(m["summary"], created=short(m["summary"]["created_at"]), running=(m["server"] or {}).get("state", "-"))
               for m in r["matches"]], ["match", "mode", "state", "running", "address", "created", "reason", "cause"])
        if r["orphans"]:
            print("\norphans (no match on record; a sweep removes them):")
            table(r["orphans"], ["name", "match", "state", "address"])
    elif cmd == "start":
        body, accounts, i = {}, [], 0
        names = {"--mode": ("mode", str), "--wins": ("wins", int), "--seed": ("world_seed", int),
                 "--grade": ("grade", str)}
        while i < len(args):
            if args[i] in names and i + 1 < len(args):
                key, kind = names[args[i]]
                body[key] = kind(args[i + 1])
                i += 2
            else:
                accounts.append(args[i])
                i += 1
        body["accounts"] = accounts
        show(post("/v1/admin/servers", body))
    elif cmd == "tickets" and args:
        show(get(f"/v1/admin/servers/{args[0]}/tickets"))
    elif cmd == "stop" and args:
        show(delete(f"/v1/admin/servers/{args[0]}"))
    elif cmd == "sweep":
        show(post("/v1/admin/sweep"))
    elif cmd == "caps":
        if len(args) == 2:
            show(put("/v1/admin/caps", {"max_servers": int(args[0]), "joust_lifetime_sec": int(args[1])}))
        else:
            show(get("/v1/admin/caps"))
    elif cmd == "queues":
        table([dict(v, name=k) for k, v in get("/v1/admin/queues").items()], ["name", "open", "message"])
    elif cmd == "queue" and len(args) >= 2 and args[1] in ("open", "close"):
        message = " ".join(args[2:]) or ("" if args[1] == "open" else "Not open yet.")
        put(f"/v1/admin/queues/{args[0]}", {"open": args[1] == "open", "message": message})
        table([dict(v, name=k) for k, v in get("/v1/admin/queues").items()], ["name", "open", "message"])
    elif cmd == "waiting":
        w = get("/v1/admin/waiting")
        print(f"{w['connected']} connected, servers {'busy' if w['servers_busy'] else 'free'}")
        table([dict(x, queues="+".join(x["queues"])) for x in w["waiting"]],
              ["steam_id", "persona", "queues", "seconds", "standing", "connected"])
        if w["found"]:
            print()
            table([dict(f, players=" vs ".join(f["players"])) for f in w["found"]],
                  ["id", "mode", "players", "accepted", "match", "busy", "seconds"])
    elif cmd == "lobbies":
        rows = get("/v1/admin/lobbies")["lobbies"]
        for lb in rows:
            print(f"{lb['id']} {lb['kind']} {lb['code']} {lb['state']} {lb['grade']} build {lb['build']}"
                  f"{' match ' + lb['match'] if lb.get('match') else ''}{' (servers busy)' if lb['busy'] else ''}, {lb['seconds']} s")
            table(lb["members"], ["steam_id", "persona", "ready", "connected"])
        if not rows:
            print("No lobbies.")
    elif cmd == "bans":
        table([dict(b, at=short(b["at"]), lifted_at=short(b["lifted_at"])) for b in get("/v1/admin/bans")],
              ["steam_id", "reason", "by", "at", "lifted_at", "lifted_by"])
    elif cmd == "ban" and len(args) >= 2:
        show(post("/v1/admin/bans", {"steam_id": args[0], "reason": " ".join(args[1:])}))
    elif cmd == "unban" and args:
        show(delete(f"/v1/admin/bans/{args[0]}"))
    elif cmd == "players":
        q = urllib.request.quote(" ".join(args))
        table([dict(p, last_seen=short(p["last_seen"])) for p in get(f"/v1/admin/players?q={q}")],
              ["steam_id", "persona", "last_seen", "last_build", "banned"])
    elif cmd == "player" and args:
        show(get(f"/v1/admin/players/{args[0]}"))
    elif cmd == "matches":
        n = int(args[0]) if args else 20
        table([dict(m, created=short(m["created_at"])) for m in get(f"/v1/admin/matches?limit={n}")],
              ["match", "mode", "origin", "state", "reason", "winner", "score_a", "score_b", "created", "cause"])
    elif cmd == "match" and args:
        show(get(f"/v1/admin/matches/{args[0]}"))
    elif cmd == "audit":
        table([dict(a, at=short(a["at"])) for a in get("/v1/admin/audit")], ["at", "admin", "action", "target", "detail"])
    else:
        die(f"Unknown or incomplete: {' '.join(argv)}\nSee: qsj_admin.sh help", 2)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
