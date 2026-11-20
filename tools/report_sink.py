#!/usr/bin/env python3
"""A stand-in for the service's result endpoint (M24): takes a dedicated server's POSTed report,
checks its signature, and writes what arrived to a file, one JSON line per POST. A signed POST to a
path ending /rematch (M26) is answered as the service answers it: the next leg's match id and its
result URL.

  tools/report_sink.py --key K --out reports.jsonl [--bind 127.0.0.1] [--port 48990] [--fail-first N]

The signature is X-QSJ-Signature: sha256=<hex>, an HMAC-SHA256 of the exact body under the match's
report key (scripts/online/match_report.gd). A good one is answered 200; a bad one 401, and still
written down, so a check can see it was refused. --fail-first answers the first N POSTs 503, to see
the server try again. Standard library only. Stops on SIGTERM.
"""
import argparse
import base64
import hashlib
import hmac
import json
import signal
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def unb64url(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--key", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--bind", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=48990)
    ap.add_argument("--fail-first", type=int, default=0)
    args = ap.parse_args()
    key = unb64url(args.key)
    state = {"seen": 0}

    class Sink(BaseHTTPRequestHandler):
        def do_POST(self):  # noqa: N802 - the stdlib's name
            length = int(self.headers.get("Content-Length", "0") or 0)
            body = self.rfile.read(length)
            state["seen"] += 1
            if state["seen"] <= args.fail_first:
                self._answer(503, {"error": "try again"})
                self._write({"path": self.path, "status": 503, "verified": None})
                return
            given = self.headers.get("X-QSJ-Signature", "")
            want = "sha256=" + hmac.new(key, body, hashlib.sha256).hexdigest()
            ok = hmac.compare_digest(given, want)
            try:
                parsed = json.loads(body)
            except ValueError:
                parsed = None
            self._write({"path": self.path, "status": 200 if ok else 401, "verified": ok,
                         "match": self.headers.get("X-QSJ-Match", ""), "body": parsed})
            if ok and self.path.endswith("/rematch") and isinstance(parsed, dict):
                # A casual rematch (M26): the next leg's id and where its result goes, as the service answers.
                leg = f"{parsed.get('match', '')}-{int(parsed.get('leg', 2))}"
                host = self.headers.get("Host", f"{args.bind}:{args.port}")
                self._answer(200, {"ok": True, "match": leg, "report_url": f"http://{host}/v1/matches/{leg}/result"})
                return
            self._answer(200 if ok else 401, {"ok": ok})

        def _answer(self, code, payload):
            data = json.dumps(payload).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def _write(self, record):
            with open(args.out, "a", encoding="utf-8") as f:
                f.write(json.dumps(record) + "\n")

        def log_message(self, fmt, *a):  # quiet: the file is the record
            pass

    server = ThreadingHTTPServer((args.bind, args.port), Sink)

    # Out of serve_forever by an exception: shutdown() from a handler on the serving thread waits
    # for the loop it is interrupting, for ever, with the port still held.
    def stop(*_):
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, stop)
    print(f"report sink on {args.bind}:{args.port}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
