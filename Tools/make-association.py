#!/usr/bin/env python3
"""Emit an AASA file for review. No credentials, network, or changes to the site."""
import argparse
import json
import re
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("--prefix", required=True, help="Actual App ID prefix, without the trailing dot")
parser.add_argument("--existing", type=Path, help="Existing JSON file from this domain")
parser.add_argument("--output", type=Path, required=True, help="New local file, never overwritten")
args = parser.parse_args()
if not re.fullmatch(r"[A-Z0-9]{10}", args.prefix):
    parser.error("Use the 10-character App ID prefix from the signed app.")
app = args.prefix + ".studio.naus.app"
clip = app + ".Clip"
paths = ["/clip/dining", "/clip/dining/"]
def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            parser.error("Duplicate JSON key: " + key)
        result[key] = value
    return result

existing = json.loads(args.existing.read_text(encoding="utf-8"), object_pairs_hook=unique) if args.existing else {}
if not isinstance(existing, dict):
    parser.error("Check the existing file; expected one JSON object.")
for key in ("appclips", "applinks"):
    if not isinstance(existing.setdefault(key, {}), dict):
        parser.error("Invalid AASA service: " + key)
apps = existing["appclips"].setdefault("apps", [])
items = existing["applinks"].setdefault("details", [])
if not isinstance(apps, list) or not all(isinstance(x, str) for x in apps):
    parser.error("appclips.apps must contain application identifiers")
if not isinstance(items, list) or not all(isinstance(x, dict) for x in items):
    parser.error("Merge this domain's custom applinks format manually.")
if clip not in apps:
    apps.append(clip)
entry = {"appIDs": [app], "components": [{"/": path} for path in paths]}
if entry not in items:
    if any(x.get("appID") == app or app in x.get("appIDs", []) for x in items):
        parser.error("The parent already has rules. Review the existing rules and merge these two paths manually.")
    items.append(entry)
payload = (json.dumps(existing, ensure_ascii=False, indent=2, allow_nan=False) + "\n").encode("utf-8")
if len(payload) > 128 * 1024:
    parser.error("Review file size and merge manually.")
with args.output.open("xb") as handle:
    handle.write(payload)
print("Generated locally. Review before publishing:", args.output)
