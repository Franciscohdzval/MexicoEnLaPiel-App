#!/usr/bin/env python3
"""Check an exported .app or archive's app bundle without contacting any service."""
import argparse
import plistlib
import re
from pathlib import Path
from urllib.parse import urlsplit


def public_https(value):
    if not isinstance(value, str) or "$" in value or "example." in value.lower():
        return False
    try:
        url = urlsplit(value)
        return (url.scheme == "https" and bool(url.hostname) and not url.username
                and not url.password and url.hostname not in ("localhost", "127.0.0.1", "::1"))
    except ValueError:
        return False


def check(app):
    errors = []
    try:
        info = plistlib.loads((app / "Info.plist").read_bytes())
    except (OSError, ValueError, plistlib.InvalidFileException):
        return ["Cannot read the app Info.plist."]
    for key in ("CommunityAPIBaseURL", "CommunityPrivacyURL", "CommunityTermsURL"):
        if not public_https(info.get(key)):
            errors.append(key + " must contain a real HTTPS URL.")
    email = info.get("CommunitySupportEmail", "")
    if not isinstance(email, str) or not re.fullmatch(r"[^\s@$]+@[^\s@$]+\.[^\s@$]+", email) or "example." in email.lower():
        errors.append("CommunitySupportEmail must contain a monitored email address.")
    for key in ("NSLocationWhenInUseUsageDescription", "CFBundleIdentifier", "CFBundleVersion"):
        if not info.get(key):
            errors.append(key + " is missing.")
    try:
        manifest = plistlib.loads((app / "PrivacyInfo.xcprivacy").read_bytes())
        if not manifest.get("NSPrivacyAccessedAPITypes"):
            errors.append("Privacy manifest has no required-reason API declarations.")
        if not manifest.get("NSPrivacyCollectedDataTypes"):
            errors.append("Privacy manifest has no collected-data declarations.")
    except (OSError, ValueError, plistlib.InvalidFileException):
        errors.append("PrivacyInfo.xcprivacy is missing or invalid.")
    if not (info.get("CFBundleIcons") or info.get("CFBundleIcons~ipad")):
        errors.append("App icon metadata is missing.")
    return errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, help="Path to the built .app directory")
    args = parser.parse_args()
    errors = check(args.app)
    for error in errors:
        print("BLOCKER:", error)
    if errors:
        raise SystemExit(1)
    print("Local release configuration checks passed. Verify live URLs and App Store disclosures separately.")


if __name__ == "__main__":
    main()
