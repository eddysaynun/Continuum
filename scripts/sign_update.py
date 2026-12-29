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


def run_signer(key_args, *args, secret=None):
    # sign_update can echo malformed input in diagnostics. Never log key material.
    result = subprocess.run(
        [TOOLS / "sign_update", *key_args, *args],
        check=False,
        input=secret,
        text=True,
        capture_output=True,
    )
    if result.returncode:
        raise SystemExit("Sparkle signature operation failed. Check the key and file.")
    return result.stdout.strip()


def sign_feed(info, package, url, output, key_args, notes, *, secret=None):
    signature = run_signer(key_args, "-p", package, secret=secret)
    run_signer(key_args, "--verify", package, signature, secret=secret)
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
    run_signer(key_args, output, secret=secret)
    run_signer(key_args, "--verify", output, secret=secret)
    return signature


def check_distribution(info, expanded):
    """Check the productbuild manifest even on hosts ineligible to install it."""
    product = ET.parse(expanded / "Distribution").getroot()

    def values(path, attribute):
        return [node.get(attribute) for node in product.findall(path)]

    package_id = "com.edward.continuum.pkg"
    version = info["CFBundleShortVersionString"]
    systems = "volume-check/allowed-os-versions/os-version"
    packages = [
        (ref.get("id"), ref.get("version"), ref.text.strip())
        for ref in product.findall("pkg-ref")
        if ref.text and ref.text.strip()
    ]
    if (
        product.tag != "installer-gui-script"
        or values("options", "hostArchitectures") != ["arm64"]
        or values("options", "require-scripts") != ["false"]
        or product.find(".//script") is not None
        or values(systems, "min") != [info["LSMinimumSystemVersion"]]
        or values("choices-outline//line", "choice") != ["continuum"]
        or values("choice", "id") != ["continuum"]
        or values("choice/pkg-ref", "id") != [package_id]
        or packages != [(package_id, version, "#ContinuumCore.pkg")]
    ):
        raise SystemExit("Invalid installer distribution or component selection.")


def check_package(info, package):
    with tempfile.TemporaryDirectory() as directory:
        expanded = Path(directory) / "expanded"
        subprocess.run(["pkgutil", "--expand-full", package, expanded], check=True)
        check_distribution(info, expanded)
        payload = expanded / "ContinuumCore.pkg/Payload"
        installed = payload / "Applications/Continuum.app/Contents/Info.plist"
        if plistlib.loads(installed.read_bytes()) != info:
            raise SystemExit(
                "The packaged app metadata differs from packaging/Info.plist"
            )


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
    check_package(info, package)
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
