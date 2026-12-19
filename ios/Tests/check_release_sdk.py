#!/usr/bin/env python3
"""Check the Apple April 2027 SDK requirement before distribution.

Run without arguments before building; pass --archive after creating an
iOS device archive. This does not change signing, build settings or files.
"""
import argparse
import plistlib
import re
import subprocess
import sys
from pathlib import Path

MIN_MAJOR = 27


def require_major(version, label):
    if not isinstance(version, str) or not re.fullmatch(r"\d+(?:\.\d+)*", version):
        raise ValueError(f"{label}: unrecognized version {version!r}")
    if int(version.split(".")[0]) < MIN_MAJOR:
        raise ValueError(f"{label}: {version}; require {MIN_MAJOR} or later")
    print(f"OK: {label}: {version}")


def output(*command):
    return subprocess.check_output(command, text=True).strip()


def check_toolchain():
    version = output("xcodebuild", "-version")
    match = re.search(r"^Xcode (\d+(?:\.\d+)*)\s*$", version, re.MULTILINE)
    if not match:
        raise ValueError(f"Unrecognized Xcode version: {version!r}")
    require_major(match.group(1), "Xcode")
    require_major(output("xcrun", "--sdk", "iphoneos", "--show-sdk-version"), "iOS device SDK")


def check_bundle(bundle):
    with (bundle / "Info.plist").open("rb") as source:
        info = plistlib.load(source)
    sdk = info.get("DTSDKName")
    match = re.fullmatch(r"iphoneos(\d+(?:\.\d+)*)", sdk or "")
    if not match:
        raise ValueError(f"{bundle.name}: expected device SDK metadata, got {sdk!r}")
    require_major(match.group(1), f"{bundle.name} SDK")
    xcode = info.get("DTXcode")
    if not isinstance(xcode, str) or not xcode.isdecimal() or int(xcode) < MIN_MAJOR * 100:
        raise ValueError(f"{bundle.name}: invalid or old DTXcode {xcode!r}")
    print(f"OK: {bundle.name} DTXcode: {xcode}")


def check_archive(archive):
    apps = sorted((archive / "Products" / "Applications").glob("*.app"))
    if len(apps) != 1:
        raise ValueError(f"Expected exactly one archived app; found {len(apps)}")
    app = apps[0]
    monitor = app / "PlugIns" / "GuardMonitor.appex"
    if not monitor.is_dir():
        raise ValueError("Archive is missing the embedded GuardMonitor.appex")
    check_bundle(app)
    for extension in sorted((app / "PlugIns").glob("*.appex")):
        check_bundle(extension)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, help="Path to an existing device .xcarchive")
    args = parser.parse_args()
    try:
        check_toolchain()
        if args.archive is not None:
            check_archive(args.archive)
    except (OSError, subprocess.CalledProcessError, ValueError, TypeError, plistlib.InvalidFileException) as exc:
        print(f"SDK check failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
