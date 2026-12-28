#!/usr/bin/env python3
"""Puts ios/scripts/session-lab.py on the local network behind pairing and Basic auth.

session-lab listens on loopback only and has no pairing. This forwards /api/* to it, so a phone can
test the real network path. It serves the lab's synthetic data only. Stop it when you're done.

    python3 ios/scripts/session-lab.py serve          # in one terminal
    python3 harmony/scripts/lan-lab.py --bind <ip>    # in another; prints a single-use pairing link
"""

import argparse
import base64
import http.client
import json
import secrets
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CODE = secrets.token_urlsafe(8)
TOKEN = secrets.token_urlsafe(24)
spent = False


class Handler(BaseHTTPRequestHandler):
    upstream_port = 4110

    def log_message(self, template, *args):
        # The request path can carry the pairing code.
        print(f"{self.client_address[0]} {self.command} {self.path.split('?')[0].replace(CODE, '<code>')}", flush=True)

    def reply(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        global spent
        if self.path.startswith("/auth/connect/"):
            if spent or not secrets.compare_digest(self.path.rsplit("/", 1)[1], CODE):
                return self.reply(401, {"error": "Unknown or used code"})
            spent = True
            return self.reply(200, {"token": TOKEN, "device": {"name": "Lab Mac"}})
        expected = "Basic " + base64.b64encode(f"opencode:{TOKEN}".encode()).decode()
        if not secrets.compare_digest(self.headers.get("Authorization", ""), expected):
            return self.reply(401, {"error": "Unauthorized"})
        if not self.path.startswith("/api/"):
            return self.reply(404, {"error": "Not found"})
        upstream = http.client.HTTPConnection("127.0.0.1", self.upstream_port, timeout=120)
        try:
            upstream.request("GET", self.path, headers={"Accept": self.headers.get("Accept", "*/*")})
            response = upstream.getresponse()
            self.send_response(response.status)
            self.send_header("Content-Type", response.getheader("Content-Type", "application/json"))
            length = response.getheader("Content-Length")
            if length:
                self.send_header("Content-Length", length)
            self.send_header("Connection", "close")
            self.end_headers()
            # read1 passes each event on as it arrives.
            while chunk := response.read1(65536):
                self.wfile.write(chunk)
                self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            upstream.close()
            self.close_connection = True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bind", required=True, help="This computer's address on the local network")
    parser.add_argument("--port", type=int, default=4111)
    parser.add_argument("--upstream-port", type=int, default=4110)
    args = parser.parse_args()
    Handler.upstream_port = args.upstream_port
    server = ThreadingHTTPServer((args.bind, args.port), Handler)
    server.daemon_threads = True
    print(f"PAIR http://{args.bind}:{args.port}/auth/connect/{CODE}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
