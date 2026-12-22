#!/usr/bin/env python3
"""Inspect a local signed NAUS archive. Never upload or change it."""
import argparse
import plistlib
import subprocess
from pathlib import Path


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_bundle(bundle):
    with (bundle / "Info.plist").open("rb") as source:
        info = plistlib.load(source)
    subprocess.run(["codesign", "--verify", "--strict", str(bundle)], check=True)
    raw = subprocess.check_output(["codesign", "-d", "--entitlements", ":-", str(bundle)])
    return info, plistlib.loads(raw)


def validate(app, clip, previous_build=None):
    main, parent = app
    child, entitlements = clip
    for key in ("CFBundleShortVersionString", "CFBundleVersion"):
        require(main.get(key) and main[key] == child.get(key), f"Version mismatch: {key}")
    if previous_build is not None:
        require(int(main["CFBundleVersion"]) > previous_build, "Increment build number before upload")
    require(isinstance(child.get("NSAppClip"), dict), "Missing NSAppClip")
    parent_id = parent.get("application-identifier", "")
    prefix, _, bundle_id = parent_id.partition(".")
    require(prefix and bundle_id == main["CFBundleIdentifier"] == "studio.naus.app",
            "Check parent ID and DiningPlan URL configuration")
    require(child["CFBundleIdentifier"] == bundle_id + ".Clip" and
            entitlements.get("application-identifier") == parent_id + ".Clip", "Check Clip ID")
    team = "com.apple.developer.team-identifier"
    require(parent.get(team) and parent[team] == entitlements.get(team), "Check signing teams")
    require(entitlements.get("com.apple.developer.parent-application-identifiers") == [parent_id],
            "Check signed parent entitlement")
    require(entitlements.get("com.apple.developer.on-demand-install-capable") is True,
            "Missing App Clip capability")
    domains = "com.apple.developer.associated-domains"
    require("appclips:naus.studio" in entitlements.get(domains, []) and
            {"appclips:naus.studio", "applinks:naus.studio"}.issubset(parent.get(domains, [])),
            "Check associated domains")
    return prefix


def single(directory):
    bundles = list(directory.glob("*.app"))
    require(len(bundles) == 1, f"Expected one .app in {directory}")
    return bundles[0]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--previous-build", type=int, help="Last uploaded integer build number")
    args = parser.parse_args()
    try:
        app = single(args.archive / "Products/Applications")
        clip = single(app / "AppClips")
        prefix = validate(read_bundle(app), read_bundle(clip), args.previous_build)
    except (KeyError, ValueError, OSError, plistlib.InvalidFileException, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    print("Signed bundle checks passed. AASA App ID prefix:", prefix)
