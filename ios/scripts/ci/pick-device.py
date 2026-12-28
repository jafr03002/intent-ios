#!/usr/bin/env python3
"""Pick (or create) the simulator for a run. Prints its UDID; name + runtime on stderr.

Env: DEVICE  simulator name, iPhone or iPad (blank = newest iPhone Pro)
     IOS     system version, "17.5" or "18" (blank = the newest that runs DEVICE).
             A version the image doesn't have is downloaded from Apple (several GB).
"""
import json, os, re, subprocess, sys

want, ios = os.environ.get("DEVICE", "").strip(), os.environ.get("IOS", "").strip()


def simctl(*args):
    return subprocess.run(["xcrun", "simctl", *args], check=True, capture_output=True, text=True).stdout


def num(version):
    return tuple(int(x) for x in version.split("."))


def slug(name):
    return re.sub(r"[^A-Za-z0-9]+", "-", name).strip("-").lower()


def type_id(runtime):
    # By identifier too: Apple names the XR "iPhone X\u0280" (small capital R).
    for t in runtime.get("supportedDeviceTypes", []):
        if t["name"] == want or t["identifier"].rsplit(".", 1)[-1].strip("-").lower() == slug(want):
            return t["identifier"]


def runtimes():
    found = [r for r in json.loads(simctl("list", "runtimes", "available", "-j"))["runtimes"]
             if r.get("platform", "iOS") == "iOS"
             and (not ios or num(r["version"])[: len(num(ios))] == num(ios))]
    return sorted(found, key=lambda r: num(r["version"]), reverse=True)


if ios and not runtimes():
    print(f"downloading iOS {ios} runtime", file=sys.stderr)
    done = subprocess.run(["sudo", "xcodebuild", "-downloadPlatform", "iOS", "-buildVersion", ios],
                          capture_output=True, text=True)
    if done.returncode:
        sys.exit(f"iOS {ios} download failed: {(done.stdout + done.stderr)[-600:]}")

devices = json.loads(simctl("list", "devices", "available", "-j"))["devices"]
for r in runtimes():
    fits = [d for d in devices.get(r["identifier"], [])
            if (d["name"] == want if want else d["name"].startswith("iPhone"))]
    if fits:
        best = max(fits, key=lambda d: ("Pro" in d["name"] and "Max" not in d["name"], d["name"]))
        udid, name = best["udid"], best["name"]
    elif want and type_id(r):
        udid, name = simctl("create", want, type_id(r), r["identifier"]).strip(), want
    else:
        continue
    print(udid)
    print(f"{name}\n{r['identifier']}", file=sys.stderr)
    break
else:
    for r in runtimes():
        print(r["version"], [t["name"] for t in r.get("supportedDeviceTypes", [])], file=sys.stderr)
    sys.exit(f"no simulator for device '{want}' on iOS '{ios or 'any'}'")
