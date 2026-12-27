#!/bin/bash
# Prints the UDID of an available iPhone on the newest installed iOS runtime.
# CI and the local checks both pick a simulator this way: asking xcodebuild for
# `name=…` pins OS:latest, and the newest runtime need not carry every name.
set -euo pipefail

xcrun simctl list devices available --json | python3 -c '
import json, sys

devices = json.load(sys.stdin)["devices"]

def version(runtime):
    tag = runtime.split("iOS-")[-1].replace("-", ".")
    return tuple(int(part) for part in tag.split(".") if part.isdigit())

best = None
for runtime, entries in devices.items():
    if "iOS-" not in runtime:
        continue
    for entry in entries:
        if not entry.get("isAvailable") or not entry["name"].startswith("iPhone"):
            continue
        key = version(runtime)
        if best is None or key > best[0]:
            best = (key, entry["udid"])

print(best[1] if best else "")
'
