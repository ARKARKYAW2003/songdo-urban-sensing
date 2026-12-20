#!/usr/bin/env python3
"""Mock downstream receiver for Songdo Sensor Grid packets (handbook sec. 6.1, week 6).

Run:    python integration/mock_receiver.py [--port 8080]
Listens on http://localhost:8080/api/v1/telemetry
Every POSTed packet is checked against Sensor Grid schema 1.0.
  valid packet   -> HTTP 200 {"status": "ok", ...} and one line appended to received_telemetry.jsonl
  invalid packet -> HTTP 400 {"status": "rejected", "errors": [...]}
Standard library only.
"""
import argparse, json, os, re, sys
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer

FLAGS = {"GOOD", "DROPOUT", "OUT_OF_RANGE", "SUSPECT_JUMP"}
REC_FIELDS = ["timestamp", "channel", "raw_value", "filtered_value", "unit", "quality_flag"]
TS = re.compile(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{3})?Z$")
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "received_telemetry.jsonl")


def validate(p):
    err = []
    if not isinstance(p, dict):
        return ["packet is not a JSON object"]
    if p.get("schema_version") != "1.0":
        err.append("schema_version must be '1.0'")
    if not isinstance(p.get("generated_at"), str) or not TS.match(p["generated_at"]):
        err.append("generated_at must be an ISO-8601 UTC time")
    if not isinstance(p.get("station_id"), str) or not p["station_id"].startswith("STATION_"):
        err.append("station_id missing or not STATION_*")
    for k, lo, hi in (("latitude", -90, 90), ("longitude", -180, 180)):
        if not isinstance(p.get(k), (int, float)) or not lo <= p[k] <= hi:
            err.append(k + " missing or out of range")
    recs = p.get("records")
    if not isinstance(recs, list) or not recs:
        err.append("records must be a non-empty list")
        return err
    for i, r in enumerate(recs):
        if not isinstance(r, dict) or any(f not in r for f in REC_FIELDS):
            err.append("record %d is missing a field" % i); break
        if not TS.match(str(r["timestamp"])):
            err.append("record %d: bad timestamp" % i); break
        if r["quality_flag"] not in FLAGS:
            err.append("record %d: bad quality_flag %r" % (i, r["quality_flag"])); break
    return err


class Handler(BaseHTTPRequestHandler):
    def _send(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self._send(200, {"service": "songdo mock receiver", "endpoint": "/api/v1/telemetry"})

    def do_POST(self):
        if self.path.rstrip("/") != "/api/v1/telemetry":
            return self._send(404, {"status": "not found"})
        n = int(self.headers.get("Content-Length", 0))
        try:
            pkt = json.loads(self.rfile.read(n).decode("utf-8"))
        except ValueError:
            return self._send(400, {"status": "rejected", "errors": ["body is not valid JSON"]})
        errors = validate(pkt)
        if errors:
            return self._send(400, {"status": "rejected", "errors": errors})
        with open(OUT, "a", encoding="utf-8") as f:
            f.write(json.dumps({"received_at": datetime.now(timezone.utc).isoformat(), "packet": pkt}) + "\n")
        self._send(200, {"status": "ok", "station_id": pkt["station_id"], "records": len(pkt["records"])})

    def log_message(self, fmt, *args):
        sys.stderr.write("[receiver] " + fmt % args + "\n")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8080)
    a = ap.parse_args()
    print("Songdo mock receiver on http://localhost:%d/api/v1/telemetry  (Ctrl+C to stop)" % a.port)
    HTTPServer(("127.0.0.1", a.port), Handler).serve_forever()
