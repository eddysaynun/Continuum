#!/usr/bin/env python3
"""Prepare a signed Sparkle appcast locally. Never upload or change the live feed."""

import plistlib
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / ".build/artifacts/sparkle/Sparkle/bin"
NAMESPACE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ACCOUNT = "com.edward.continuum.sparkle"


def sign_feed(info, package, url, output, key_args, notes):
    signer = [TOOLS / "sign_update", *key_args]
    signature = subprocess.check_output([*signer, "-p", package], text=True).strip()
    subprocess.run([*signer, "--verify", package, signature], check=True)
    rss = ET.Element("rss", version="2.0", attrib={"xmlns:sparkle": NAMESPACE})
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "Continuum"
    ET.SubElement(channel, "sparkle:bundleIdentifier").text = info["CFBundleIdentifier"]
    item = ET.SubElement(channel, "item")
    version = info["CFBundleShortVersionString"]
    ET.SubElement(item, "title").text = f"Continuum {version}"
    ET.SubElement(item, "sparkle:version").text = info["CFBundleVersion"]
    ET.SubElement(item, "sparkle:shortVersionString").text = version
    ET.SubElement(item, "sparkle:minimumSystemVersion").text = info[
        "LSMinimumSystemVersion"
    ]
    ET.SubElement(item, "description", {"sparkle:format": "plain-text"}).text = notes
    ET.SubElement(
        item,
        "enclosure",
        {
            "url": url,
            "length": str(package.stat().st_size),
            "type": "application/octet-stream",
            "sparkle:installationType": "package",
            "sparkle:edSignature": signature,
        },
    )
    ET.ElementTree(rss).write(output, encoding="utf-8", xml_declaration=True)
    subprocess.run([*signer, output], check=True)
    subprocess.run([*signer, "--verify", output], check=True)
    return signature


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("notes", type=Path, help="Plain-text release notes")
    args = parser.parse_args()
    info = plistlib.loads((ROOT / "packaging/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    package = ROOT / "build" / f"Continuum-{version}-arm64.pkg"
    output = ROOT / "build/appcast.xml"
    if not package.is_file():
        raise SystemExit(
            f"Missing {package.name}. Build the notarized release with make release-dmg first."
        )
    subprocess.run(["xcrun", "stapler", "validate", package], check=True)
    subprocess.run(["spctl", "--assess", "--type", "install", package], check=True)
    with tempfile.TemporaryDirectory() as directory:
        expanded = Path(directory) / "expanded"
        subprocess.run(["pkgutil", "--expand-full", package, expanded], check=True)
        payload = expanded / "ContinuumCore.pkg/Payload"
        installed = payload / "Applications/Continuum.app/Contents/Info.plist"
        if plistlib.loads(installed.read_bytes()) != info:
            raise SystemExit(
                "The packaged app metadata differs from packaging/Info.plist"
            )
    key_args = ["--account", ACCOUNT]
    public_key = subprocess.check_output(
        [TOOLS / "generate_keys", *key_args, "-p"], text=True
    ).strip()
    if public_key != info["SUPublicEDKey"]:
        raise SystemExit(
            "Signing key does not match the public key embedded in Continuum"
        )
    url = f"https://github.com/eddysaynun/Continuum/releases/download/v{version}/{package.name}"
    sign_feed(info, package, url, output, key_args, args.notes.read_text().strip())
    print(f"Review {output} before replacing updates/appcast.xml after publication.")
