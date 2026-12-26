#!/usr/bin/env python3
"""Writes the install list ("source") that SideStore and AltStore read to install and update Rezo,
for one GitHub release, from the built Rezo.ipa.

    python3 scripts/make-source.py build/ipa/Rezo.ipa --repo radioactive11/rezo-ios --tag v1.0.0

AltStore refuses to install an app whose source doesn't match it exactly (its version, build
number, permissions and privacy texts), so all of those are read from the .ipa itself rather than
typed in. Format: https://faq.altstore.io/developers/make-a-source
"""

import argparse
import datetime
import json
import os
import plistlib
import subprocess
import sys
import tempfile
import zipfile

DESCRIPTION = (
    "Rezo for iPhone: stream music, follow artists, make playlists with friends and read "
    "synced lyrics. Sign in with Google or Discord."
)
# Added by whoever signs the app, so AltStore says to leave them out.
SIGNER_ENTITLEMENTS = {"application-identifier", "com.apple.developer.team-identifier"}


def app_folder(names):
    for name in names:
        parts = name.split("/")
        if len(parts) >= 2 and parts[0] == "Payload" and parts[1].endswith(".app"):
            return f"Payload/{parts[1]}"
    sys.exit("No Payload/<name>.app inside the .ipa")


def entitlements(ipa, app, info):
    """The permissions signed into the app (the storage it shares with its widgets)."""
    binary = f"{app}/{info['CFBundleExecutable']}"
    with tempfile.TemporaryDirectory() as tmp, zipfile.ZipFile(ipa) as z:
        path = z.extract(binary, tmp)
        found = subprocess.run(
            ["codesign", "-d", "--entitlements", "-", "--xml", path],
            capture_output=True,
        ).stdout
    if not found.strip():
        return []
    return sorted(set(plistlib.loads(found)) - SIGNER_ENTITLEMENTS)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("ipa")
    parser.add_argument("--repo", required=True, help="owner/name on GitHub")
    parser.add_argument("--tag", required=True, help="the release's tag, e.g. v1.0.0")
    args = parser.parse_args()

    with zipfile.ZipFile(args.ipa) as z:
        app = app_folder(z.namelist())
        info = plistlib.loads(z.read(f"{app}/Info.plist"))

    releases = f"https://github.com/{args.repo}/releases"
    download = f"{releases}/download/{args.tag}"
    version = info["CFBundleShortVersionString"]
    date = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")
    size = os.path.getsize(args.ipa)

    source = {
        "name": "Rezo",
        "identifier": f"{info['CFBundleIdentifier']}.source",
        "sourceURL": f"{releases}/latest/download/source.json",
        "website": f"https://github.com/{args.repo}",
        "apps": [
            {
                "name": info.get("CFBundleDisplayName", "Rezo"),
                "bundleIdentifier": info["CFBundleIdentifier"],
                "developerName": args.repo.split("/")[0],
                "localizedDescription": DESCRIPTION,
                "iconURL": f"{download}/icon.png",
                "category": "entertainment",
                "versions": [
                    {
                        "version": version,
                        "buildVersion": info["CFBundleVersion"],
                        "date": date,
                        "downloadURL": f"{download}/Rezo.ipa",
                        "size": size,
                        "minOSVersion": info.get("MinimumOSVersion", "18.0"),
                    }
                ],
                "appPermissions": {
                    "entitlements": entitlements(args.ipa, app, info),
                    "privacy": {k: v for k, v in sorted(info.items()) if k.endswith("UsageDescription")},
                },
                # The same details in the older layout, for older SideStore and AltStore versions.
                "version": version,
                "versionDate": date,
                "downloadURL": f"{download}/Rezo.ipa",
                "size": size,
            }
        ],
        "news": [],
    }
    json.dump(source, sys.stdout, indent=2, ensure_ascii=False)
    print()


if __name__ == "__main__":
    main()
