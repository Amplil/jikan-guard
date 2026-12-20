#!/usr/bin/env python3
"""Audit a *merged* Android manifest before releasing an advertising build.

Examples (run from repository root; find the exact AGP output path first):
  python3 scripts/check_ad_manifest.py --mode noads path/to/AndroidManifest.xml
  python3 scripts/check_ad_manifest.py --mode test path/to/AndroidManifest.xml
  # For a debug UMP test using -PadmobConsentTestAppId, also pass that App ID:
  python3 scripts/check_ad_manifest.py --mode test \
    --expected-app-id ca-app-pub-<publisher>~<app> path/to/AndroidManifest.xml
  python3 scripts/check_ad_manifest.py --mode production \
    --expected-app-id ca-app-pub-<publisher>~<app> path/to/AndroidManifest.xml

The manifest must be decoded XML. For APK/AAB output, first use an official
Android tool to obtain its final manifest. This does not inspect classes,
observe network traffic, or verify AdMob/Families/UMP console configuration.
"""

import argparse
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET


ANDROID = "{http://schemas.android.com/apk/res/android}"
TEST_APP_ID = "ca-app-pub-3940256099942544~3347511713"
FORBIDDEN_PERMISSIONS = {
    "com.google.android.gms.permission.AD_ID",
    "android.permission.ACCESS_ADSERVICES_AD_ID",
    "android.permission.ACCESS_ADSERVICES_ATTRIBUTION",
    "android.permission.ACCESS_ADSERVICES_TOPICS",
}
NETWORK_PERMISSIONS = {
    "android.permission.INTERNET",
    "android.permission.ACCESS_NETWORK_STATE",
}
ADS_METADATA = "com.google.android.gms.ads.APPLICATION_ID"


def audit(path, mode, expected_app_id, expected_package):
    root = ET.parse(path).getroot()
    errors = []
    if root.tag != "manifest" or root.get("package") != expected_package:
        errors.append("Expected the merged manifest for " + expected_package)
    permissions = {
        node.get(ANDROID + "name", "")
        for tag in ("uses-permission", "uses-permission-sdk-23")
        for node in root.findall(tag)
    }
    for permission in sorted(permissions & FORBIDDEN_PERMISSIONS):
        errors.append("Forbidden identifier/AdServices permission: " + permission)
    application = root.find("application")
    if application is None:
        return errors + ["Missing application element"], []
    app_ids = [
        node.get(ANDROID + "value", "")
        for node in application.findall("meta-data")
        if node.get(ANDROID + "name") == ADS_METADATA
    ]
    providers = [
        node.get(ANDROID + "name", "")
        for node in application.findall("provider")
    ]
    ad_components = [
        node.get(ANDROID + "name", "")
        for node in application
        if node.get(ANDROID + "name", "").startswith(
            ("com.google.android.gms.ads.", "com.google.android.ump.")
        )
    ]
    if mode == "noads":
        for permission in sorted(permissions & NETWORK_PERMISSIONS):
            errors.append("Ad-free build unexpectedly has network permission: " + permission)
        if app_ids or ad_components:
            errors.append("Ad-free build unexpectedly contains advertising metadata/components")
    else:
        for permission in sorted(NETWORK_PERMISSIONS - permissions):
            errors.append("Missing required advertising permission: " + permission)
        if len(app_ids) != 1:
            errors.append("Expected exactly one AdMob application ID")
        else:
            app_id = app_ids[0]
            if not re.fullmatch(r"ca-app-pub-[0-9]{16}~[0-9]{10}", app_id):
                errors.append("AdMob application ID is incomplete or unresolved")
            if mode == "test":
                expected_test_id = TEST_APP_ID if expected_app_id is None else expected_app_id
                if not re.fullmatch(r"ca-app-pub-[0-9]{16}~[0-9]{10}", expected_test_id):
                    errors.append("Debug consent audit needs a complete --expected-app-id")
                elif app_id != expected_test_id:
                    errors.append("Debug application ID differs from the expected sample/consent-test ID")
            if mode == "production":
                if not expected_app_id or not re.fullmatch(
                    r"ca-app-pub-[0-9]{16}~[0-9]{10}", expected_app_id
                ):
                    errors.append("Production audit needs a complete --expected-app-id from AdMob")
                elif app_id != expected_app_id:
                    errors.append("Packaged application ID differs from the verified AdMob ID")
                if app_id.startswith("ca-app-pub-3940256099942544"):
                    errors.append("Production manifest contains Google's sample publisher ID")
    return errors, providers


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--mode", choices=("noads", "test", "production"), required=True)
    parser.add_argument("--expected-app-id")
    parser.add_argument("--expected-package", default="jp.jarvis.dopagakiguard")
    args = parser.parse_args()
    try:
        errors, providers = audit(
            args.manifest, args.mode, args.expected_app_id, args.expected_package
        )
    except (OSError, ET.ParseError) as error:
        print("ERROR: Cannot read decoded merged manifest:", error, file=sys.stderr)
        return 2
    for error in errors:
        print("ERROR:", error, file=sys.stderr)
    if errors:
        return 1
    print("PASS: merged manifest checks for", args.mode)
    print("Providers requiring startup review:", ", ".join(providers) or "none")
    print("Manifest-only audit; dependency, packaged-code and network checks remain separate.")
    if args.mode == "test":
        print("Verify the packaged banner ad unit separately; this manifest audit checks only the App ID.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
