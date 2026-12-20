#!/usr/bin/env python3
"""POST the five station packets to the mock receiver and print the HTTP status of each.
Usage: python integration/post_telemetry.py [--url http://localhost:8080/api/v1/telemetry]
"""
import argparse, json, os, sys, urllib.error, urllib.request

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ap = argparse.ArgumentParser()
ap.add_argument("--url", default="http://localhost:8080/api/v1/telemetry")
a = ap.parse_args()
bad = 0
for t in range(1, 6):
    f = os.path.join(root, "telemetry", "S%d_telemetry.json" % t)
    data = open(f, "rb").read()
    req = urllib.request.Request(a.url, data=data, headers={"Content-Type": "application/json"}, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=10) as r:
            print("S%d  HTTP %d  %s" % (t, r.status, r.read().decode()))
    except urllib.error.HTTPError as e:
        bad += 1
        print("S%d  HTTP %d  %s" % (t, e.code, e.read().decode()))
    except OSError as e:
        print("Receiver not reachable (%s). Start it with: python integration/mock_receiver.py" % e); sys.exit(2)
sys.exit(1 if bad else 0)
