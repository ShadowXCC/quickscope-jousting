#!/usr/bin/env python3
"""Join tickets for a dedicated server (M24), as the service (M25) will mint them.

A ticket is a JWT, HS256, signed with the key made for one match; see
scripts/online/join_ticket.gd for the claims and the rules the server applies. This is a second,
independent implementation on purpose: the GDScript one verifies what this one signs, so the two
agreeing is a check on both, and the C# service will be a third.

  tools/mint_ticket.py key                                  # a fresh match key, base64url
  tools/mint_ticket.py ticket --key K --match M --account A [--name N] [--ttl 120]
                       [--issued -30] [--build 0.24.0] [--alg HS256]
  tools/mint_ticket.py token --match M --account A           # the seat token a ticket sits under
  tools/mint_ticket.py sign --key K < body                   # a report's X-QSJ-Signature value

Standard library only, like tools/net_sim.py.
"""
import argparse
import base64
import hashlib
import hmac
import json
import re
import secrets
import sys
import time
from pathlib import Path


def b64url(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def unb64url(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def build_version() -> str:
    project = Path(__file__).resolve().parent.parent / "project.godot"
    found = re.search(r'^config/version="([^"]+)"', project.read_text(), re.M)
    return found.group(1) if found else "0.0.0"


def mint(key: bytes, claims: dict, alg: str = "HS256") -> str:
    head = b64url(json.dumps({"alg": alg, "typ": "JWT"}, separators=(",", ":")).encode())
    body = b64url(json.dumps(claims, separators=(",", ":")).encode())
    signing = f"{head}.{body}".encode()
    sig = hmac.new(key, signing, hashlib.sha256).digest() if alg == "HS256" else b""
    return f"{head}.{body}.{b64url(sig)}"


def seat_token(match: str, account: str) -> str:
    return "m" + hashlib.sha256(f"{match}:{account}".encode()).hexdigest()[:15]


def sign(key: bytes, body: bytes) -> str:
    return "sha256=" + hmac.new(key, body, hashlib.sha256).hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="what", required=True)
    sub.add_parser("key")
    t = sub.add_parser("ticket")
    t.add_argument("--key", required=True)
    t.add_argument("--match", required=True)
    t.add_argument("--account", required=True)
    t.add_argument("--name", default="")
    t.add_argument("--ttl", type=int, default=120)
    t.add_argument("--issued", type=int, default=0, help="seconds from now the ticket says it was issued")
    t.add_argument("--build", default="")
    t.add_argument("--alg", default="HS256")
    k = sub.add_parser("token")
    k.add_argument("--match", required=True)
    k.add_argument("--account", required=True)
    s = sub.add_parser("sign")
    s.add_argument("--key", required=True)
    args = ap.parse_args()

    if args.what == "key":
        print(b64url(secrets.token_bytes(32)))
    elif args.what == "ticket":
        now = int(time.time()) + args.issued
        claims = {"iss": "qsj", "mid": args.match, "sub": args.account,
                  "name": args.name or f"Rider{args.account[-4:]}", "iat": now, "exp": now + args.ttl,
                  "jti": secrets.token_hex(8), "bld": args.build or build_version()}
        print(mint(unb64url(args.key), claims, args.alg))
    elif args.what == "token":
        print(seat_token(args.match, args.account))
    elif args.what == "sign":
        print(sign(unb64url(args.key), sys.stdin.buffer.read()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
