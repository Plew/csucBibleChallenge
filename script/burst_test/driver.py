#!/usr/bin/env python3
"""Only connects to a local Unix socket. Cannot target a production URL."""
import argparse
import base64
import concurrent.futures
import hashlib
import http.client
from http.cookies import SimpleCookie
from html.parser import HTMLParser
import json
import math
import os
import socket
import statistics
import struct
import threading
import time
from urllib.parse import urlencode, urlsplit


class TokenParser(HTMLParser):
    token = None
    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "meta" and attrs.get("name") == "csrf-token":
            self.token = attrs.get("content")


class UnixHTTP(http.client.HTTPConnection):
    def __init__(self, path):
        super().__init__("burst.test", timeout=120)
        self.path = path
    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.settimeout(self.timeout)
        self.sock.connect(self.path)


def percentile(values, fraction):
    if not values:
        return None
    return round(sorted(values)[max(0, math.ceil(len(values) * fraction) - 1)], 3)


class Client:
    def __init__(self, path, records, lock):
        self.path, self.records, self.lock = path, records, lock
        self.cookies = SimpleCookie()
        self.token = None
    def cookie_header(self):
        return "; ".join(f"{name}={morsel.value}" for name, morsel in self.cookies.items())
    def request(self, method, path, fields=None, label=None, redirects=0):
        if not path.startswith("/") or path.startswith("//"):
            raise ValueError("Only local relative paths are allowed")
        headers = {"Cookie": self.cookie_header(), "Origin": "https://burst.test", "X-Forwarded-Proto": "https", "Accept": "text/html"}
        if fields is not None:
            fields = dict(fields, authenticity_token=self.token or "")
            headers["Content-Type"] = "application/x-www-form-urlencoded"
        connection = UnixHTTP(self.path)
        start = time.monotonic()
        code = "exception"
        try:
            connection.request(method, path, body=urlencode(fields) if fields is not None else None, headers=headers)
            response = connection.getresponse()
            code = response.status
            for key, value in response.getheaders():
                if key.lower() == "set-cookie":
                    self.cookies.load(value)
            body = response.read().decode("utf-8", "replace")
            location = response.getheader("Location")
        finally:
            elapsed = time.monotonic() - start
            connection.close()
            with self.lock:
                self.records.append({"step": label or path.split("?")[0], "status": code, "seconds": round(elapsed, 4)})
        if code >= 400:
            raise RuntimeError(f"{method} {path.split('?')[0]} returned {code}")
        if 300 <= code < 400:
            if redirects >= 5 or not location:
                raise RuntimeError("Invalid redirect chain")
            target = urlsplit(location)
            if target.netloc and target.netloc != "burst.test":
                raise RuntimeError("Redirect outside isolated host")
            return self.request("GET", target.path + ("?" + target.query if target.query else ""),
                                label="redirect:" + target.path, redirects=redirects + 1)
        parser = TokenParser()
        parser.feed(body)
        if parser.token:
            self.token = parser.token
        return body

    def presence(self, reading_id, hold):
        if not hold:
            return {"messages": 0, "bytes": 0, "heartbeats": 0}
        ws = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        ws.settimeout(30)
        ws.connect(self.path)
        key = base64.b64encode(os.urandom(16)).decode()
        headers = (f"GET /cable HTTP/1.1\r\nHost: burst.test\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                   f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n"
                   f"Sec-WebSocket-Protocol: actioncable-v1-json\r\nOrigin: https://burst.test\r\nX-Forwarded-Proto: https\r\nCookie: {self.cookie_header()}\r\n\r\n")
        ws.sendall(headers.encode())
        stream = ws.makefile("rb")
        try:
            status = stream.readline().decode().strip()
            response_headers = {}
            while True:
                line = stream.readline().decode().strip()
                if not line:
                    break
                name, value = line.split(":", 1)
                response_headers[name.lower()] = value.strip()
            if " 101 " not in status:
                raise RuntimeError("WebSocket handshake failed: " + status)
            expected = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
            if response_headers.get("sec-websocket-accept") != expected:
                raise RuntimeError("Invalid WebSocket handshake")
            identifier = json.dumps({"channel": "ReadingPresenceChannel", "reading_id": reading_id}, separators=(",", ":"))
            def send(data, opcode=1):
                payload = json.dumps(data, separators=(",", ":")).encode() if opcode == 1 else data
                length = len(payload)
                header = bytes([0x80 | opcode, 0x80 | (length if length < 126 else 126)])
                if length >= 126:
                    header += struct.pack("!H", length)
                mask = os.urandom(4)
                ws.sendall(header + mask + bytes(byte ^ mask[i % 4] for i, byte in enumerate(payload)))
            send({"command": "subscribe", "identifier": identifier})
            end = time.monotonic() + hold
            next_heartbeat = time.monotonic() + 15
            counts = {"messages": 0, "bytes": 0, "heartbeats": 0}
            confirmed = False
            # Action Cable pings every few seconds, so reads remain bounded while idle.
            while time.monotonic() < end or not confirmed:
                header = stream.read(2)
                if len(header) != 2:
                    raise RuntimeError("WebSocket closed early")
                opcode = header[0] & 0x0f
                length = header[1] & 0x7f
                if length == 126:
                    length = struct.unpack("!H", stream.read(2))[0]
                elif length == 127:
                    length = struct.unpack("!Q", stream.read(8))[0]
                if length > 16 * 1024 * 1024:
                    raise RuntimeError("WebSocket frame exceeds test limit")
                payload = stream.read(length)
                counts["messages"] += 1
                counts["bytes"] += length
                if opcode == 8:
                    raise RuntimeError("WebSocket server closed connection")
                if opcode == 9:
                    send(payload, 10)
                if opcode == 1:
                    message = json.loads(payload)
                    if message.get("type") in ("reject_subscription", "disconnect"):
                        raise RuntimeError("Presence rejected")
                    if message.get("type") == "confirm_subscription":
                        confirmed = True
                if time.monotonic() >= next_heartbeat:
                    send({"command": "message", "identifier": identifier, "data": json.dumps({"action": "heartbeat"})})
                    counts["heartbeats"] += 1
                    next_heartbeat = time.monotonic() + 15
                if not confirmed and time.monotonic() >= end + 30:
                    raise RuntimeError("Presence never confirmed")
            send({"command": "unsubscribe", "identifier": identifier})
            send(b"", 8)
            return counts
        finally:
            stream.close()
            ws.close()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--socket", required=True)
    parser.add_argument("--fixture", required=True)
    parser.add_argument("--stages", default="25:5,100:10,400:30")
    parser.add_argument("--hold", type=int, default=30)
    parser.add_argument("--output", required=True)
    parser.add_argument("--steady-users", type=int, default=0)
    args = parser.parse_args()
    fixture = json.load(open(args.fixture))
    results = []
    counter = 0
    for stage in args.stages.split(","):
        size, ramp = stage.split(":")
        size, ramp = int(size), float(ramp)
        if not 1 <= size <= 400 or not 0 <= ramp <= 300 or not 0 <= args.hold <= 300:
            raise ValueError("Bounded test: 1..400 clients, ramp and hold up to 300 seconds")
        records, lock = [], threading.Lock()
        successful_clients = []
        started = time.monotonic()
        def journey(index):
            time.sleep(index * ramp / size)
            client = Client(args.socket, records, lock)
            number = counter + index
            before = time.monotonic()
            try:
                group = fixture["group_tokens"][number % len(fixture["group_tokens"])]
                client.request("GET", "/users/sign_up?" + urlencode({"group_invitation_token": group}), label="signup_form")
                email = f"burst{number}@example.invalid"
                password = "Synthetic-password-123"
                client.request("POST", "/users", {"user[username]": f"burst{number}", "user[email]": email,
                    "user[password]": password, "user[password_confirmation]": password}, label="signup")
                client.request("POST", "/users/sign_in", {"session[email]": email, "session[password]": password}, label="login")
                client.request("GET", "/reading?" + urlencode({"challenge_id": fixture["challenge_id"]}), label="reading")
                client.request("POST", "/user_readings", {"reading_id": fixture["reading_id"], "date": fixture["date"]}, label="check_in")
                client.request("GET", "/stats", label="stats")
                http_seconds = time.monotonic() - before
                presence = client.presence(fixture["reading_id"], args.hold)
                with lock:
                    successful_clients.append(client)
                    if len(successful_clients) % 25 == 0:
                        print(f"Completed {len(successful_clients)}/{size} journeys", flush=True)
                return {"ok": True, "http_journey_seconds": round(http_seconds, 3), "presence": presence}
            except Exception as error:
                return {"ok": False, "error": str(error), "http_journey_seconds": round(time.monotonic() - before, 3)}
        print(f"Starting {size} users over {ramp}s, presence hold {args.hold}s", flush=True)
        with concurrent.futures.ThreadPoolExecutor(max_workers=size) as pool:
            journeys = list(pool.map(journey, range(size)))
        elapsed = time.monotonic() - started
        counter += size
        steps = {}
        for step in sorted({row["step"] for row in records}):
            rows = [row for row in records if row["step"] == step]
            durations = [row["seconds"] for row in rows]
            steps[step] = {"requests": len(rows), "p50_seconds": percentile(durations, .5),
                "p95_seconds": percentile(durations, .95), "max_seconds": round(max(durations), 3),
                "errors": sum(not isinstance(row["status"], int) or row["status"] >= 400 for row in rows)}
        result = {"users": size, "ramp_seconds": ramp, "elapsed_seconds": round(elapsed, 2),
            "successful_journeys": sum(row["ok"] for row in journeys),
            "http_journey_p95_seconds": percentile([row["http_journey_seconds"] for row in journeys], .95),
            "steps": steps, "journeys": journeys}
        results.append(result)
        with open(args.output, "w") as handle:
            json.dump(results, handle, indent=2)
        print(json.dumps({key: value for key, value in result.items() if key != "journeys"}, indent=2), flush=True)
        errors = [row["error"] for row in journeys if not row["ok"]]
        if errors:
            print("Error samples:", json.dumps(errors[:10]), flush=True)
            # Do not amplify a failed smoke stage into a 400-client run.
            if len(errors) > max(2, size // 20):
                print("Stopping escalation: more than 5% of journeys failed.", flush=True)
                break
    if args.steady_users and len(successful_clients) == 400 and args.hold:
        print("Starting separate 400-connection presence wave", flush=True)
        def presence_wave(client):
            try:
                return {"ok": True, **client.presence(fixture["reading_id"], args.hold)}
            except Exception as error:
                return {"ok": False, "error": str(error)}
        with concurrent.futures.ThreadPoolExecutor(max_workers=400) as pool:
            wave = list(pool.map(presence_wave, successful_clients))
        with open(args.output + ".presence.json", "w") as handle:
            json.dump({"clients": 400, "successful": sum(row["ok"] for row in wave), "results": wave}, handle, indent=2)
        print("Presence wave successful:", sum(row["ok"] for row in wave), flush=True)
    if args.steady_users and successful_clients:
        if not 0 <= args.steady_users <= 400:
            raise ValueError("Steady users must be 0..400")
        steady_records, steady_lock = [], threading.Lock()
        def revisit(client):
            client.records, client.lock = steady_records, steady_lock
            try:
                for _ in range(3):
                    client.request("GET", "/reading?" + urlencode({"challenge_id": fixture["challenge_id"]}), label="reading")
                    client.request("GET", "/stats", label="stats")
                return True
            except Exception:
                return False
        with concurrent.futures.ThreadPoolExecutor(max_workers=5) as pool:
            outcomes = list(pool.map(revisit, successful_clients[:args.steady_users]))
        steady = {"users": len(outcomes), "concurrency": 5, "successful_users": sum(outcomes), "steps": {}}
        for step in {row["step"] for row in steady_records}:
            rows = [row for row in steady_records if row["step"] == step]
            steady["steps"][step] = {"requests": len(rows), "p50_seconds": percentile([r["seconds"] for r in rows], .5),
                "p95_seconds": percentile([r["seconds"] for r in rows], .95), "errors": sum(not isinstance(r["status"], int) or r["status"] >= 400 for r in rows)}
        with open(args.output + ".steady.json", "w") as handle:
            json.dump(steady, handle, indent=2)
        print("Steady-state:", json.dumps(steady), flush=True)
    return 0


if __name__ == "__main__":
    main()
