#!/usr/bin/env python3
"""Opens the queue's WebSocket (M26) with a player token and prints the first message: the hello.

  tools/ws_probe.py https://ca-qsj-prod-eus2.<...>.azurecontainerapps.io TOKEN BUILD

For tools/azure_check.sh: proof that Container Apps' ingress carries the upgrade to the service and
the service answers over it. A minimal client (one masked text frame out, one frame in), standard
library only, so nothing is installed for it. Exits 0 with the hello's JSON on its own line.
"""
import base64
import json
import os
import socket
import ssl
import struct
import sys
from urllib.parse import urlparse


def main() -> int:
    if len(sys.argv) != 4:
        print(__doc__)
        return 2
    url, token, build = sys.argv[1], sys.argv[2], sys.argv[3]
    u = urlparse(url)
    tls = u.scheme == "https"
    port = u.port or (443 if tls else 80)
    raw = socket.create_connection((u.hostname, port), timeout=150)
    sock = ssl.create_default_context().wrap_socket(raw, server_hostname=u.hostname) if tls else raw
    key = base64.b64encode(os.urandom(16)).decode()
    sock.sendall((f"GET /v1/queue?build={build} HTTP/1.1\r\nHost: {u.hostname}\r\nUpgrade: websocket\r\n"
                  f"Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n"
                  f"Authorization: Bearer {token}\r\n\r\n").encode())
    head = b""
    while b"\r\n\r\n" not in head:
        chunk = sock.recv(4096)
        if not chunk:
            break
        head += chunk
    status = head.split(b"\r\n", 1)[0].decode(errors="replace")
    print(status)
    if " 101 " not in status + " ":
        return 1
    rest = head.split(b"\r\n\r\n", 1)[1]

    def need(n: int) -> bytes:
        nonlocal rest
        while len(rest) < n:
            chunk = sock.recv(4096)
            if not chunk:
                raise EOFError("closed")
            rest += chunk
        out, rest = rest[:n], rest[n:]
        return out

    b0, b1 = need(2)
    length = b1 & 0x7F
    if length == 126:
        length = struct.unpack(">H", need(2))[0]
    elif length == 127:
        length = struct.unpack(">Q", need(8))[0]
    text = need(length).decode()
    print(text)
    json.loads(text)
    # A close frame, masked as a client must.
    mask = os.urandom(4)
    sock.sendall(bytes([0x88, 0x80]) + mask)
    sock.close()
    return 0 if (b0 & 0x0F) == 1 else 1


if __name__ == "__main__":
    sys.exit(main())
