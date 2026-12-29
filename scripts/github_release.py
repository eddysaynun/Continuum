"""Publish GitHub assets and optionally promote the verified PKG to Sparkle."""

import argparse
import base64
import hashlib
import json
import os
import plistlib
import re
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

from sign_update import NAMESPACE, check_package, run_signer, sign_feed

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "build/github"
REPO = "eddysaynun/Continuum"
FEED = "updates/appcast.xml"


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def api(path, *options):
    return json.loads(output("gh", "api", f"repos/{REPO}/{path}", *options))


def check_upgrade(info, previous, feed):
    for field in ("CFBundleIdentifier", "SUPublicEDKey", "SUFeedURL"):
        if info[field] != previous[field]:
            raise SystemExit(f"Unexpected change to {field}.")
    if info["SUFeedURL"] != f"https://raw.githubusercontent.com/{REPO}/main/{FEED}":
        raise SystemExit("Unexpected update feed URL.")
    channel = ET.fromstring(feed).find("channel")
    if (
        channel.findtext(f"{{{NAMESPACE}}}bundleIdentifier")
        != info["CFBundleIdentifier"]
    ):
        raise SystemExit("Appcast belongs to another product.")
    builds = [int(previous["CFBundleVersion"])]
    builds.extend(
        int(item.findtext(f"{{{NAMESPACE}}}version"))
        for item in channel.findall("item")
    )
    if int(info["CFBundleVersion"]) <= max(builds):
        raise SystemExit("Increment CFBundleVersion before publishing to Sparkle.")


def verify_signer(secret):
    if not secret:
        raise SystemExit("Missing SPARKLE_PRIVATE_KEY. No release created.")
    key_args = ["-f", "-"]
    # The same key must validate the signed feed already trusted by installed clients.
    run_signer(key_args, "--verify", ROOT / FEED, secret=secret)
    return key_args


def sparkle_notes(changes):
    # Sparkle displays plain text, while the GitHub release uses Markdown headings.
    return re.sub(r"^## ", "", changes, flags=re.MULTILINE)


def prepare_feed(info, package, changes, secret):
    latest = api("releases/latest")["tag_name"]
    metadata = api(f"contents/packaging/Info.plist?ref={latest}")
    previous = plistlib.loads(base64.b64decode(metadata["content"]))
    current = ROOT / FEED
    check_upgrade(info, previous, current.read_bytes())
    check_package(info, package)
    key_args = verify_signer(secret)
    target = OUT / "appcast.xml"
    version = info["CFBundleShortVersionString"]
    url = f"https://github.com/{REPO}/releases/download/v{version}/{package.name}"
    sign_feed(
        info, package, url, target, key_args, sparkle_notes(changes), secret=secret
    )
    return target.read_bytes()


def promote_feed(sha, tag, feed):
    # Update only the existing feed blob. A concurrent edit must not be overwritten.
    if api("commits/main")["sha"] != sha:
        raise SystemExit("Release is public, but main changed. Feed left unchanged.")
    old_blob = output("git", "rev-parse", f"{sha}:{FEED}")
    result = api(
        f"contents/{FEED}",
        "--method",
        "PUT",
        "-f",
        "branch=main",
        "-f",
        f"sha={old_blob}",
        "-f",
        f"message=chore: 发布 {tag} 的 Sparkle 更新清单",
        "-f",
        "content=" + base64.b64encode(feed).decode("ascii"),
    )
    commit = result["commit"]["sha"]
    remote = api(f"contents/{FEED}?ref={commit}")
    if base64.b64decode(remote["content"]) != feed:
        raise SystemExit("Published appcast differs from the signed file.")
    print(f"Verified Sparkle feed at {commit}")


def download(url, dest):
    subprocess.run(
        [
            "curl",
            "--fail",
            "--silent",
            "--show-error",
            "--location",
            "--retry",
            "4",
            "--retry-all-errors",
            "--max-time",
            "90",
            url,
            "-o",
            dest,
        ],
        check=True,
    )


def current_release_item(feed, info):
    root = ET.fromstring(feed)
    channel = root.find("channel")
    ns = f"{{{NAMESPACE}}}"
    items = root.findall("channel/item")
    version = info["CFBundleShortVersionString"]
    if (
        len(items) != 1
        or channel.findtext(ns + "bundleIdentifier") != info["CFBundleIdentifier"]
        or items[0].findtext(ns + "version") != info["CFBundleVersion"]
        or items[0].findtext(ns + "shortVersionString") != version
    ):
        raise SystemExit("The signed feed must match this release and build.")
    item = items[0]
    url = f"https://github.com/{REPO}/releases/download/v{version}/Continuum-{version}-arm64.pkg"
    package = item.find("enclosure")
    description = item.find("description")
    if (
        package is None
        or package.get("url") != url
        or package.get(ns + "installationType") != "package"
        or not package.get(ns + "edSignature")
        or description is None
        or description.get(ns + "format") != "plain-text"
        or len(description)
    ):
        raise SystemExit("Unexpected Sparkle package or release notes.")
    return root, description, package


def refresh_notes(info, changes, secret, *, publish):
    # Never create a release or rebuild an existing version to edit its notes.
    key_args = verify_signer(secret)
    previous = (ROOT / FEED).read_bytes()
    root, description, enclosure = current_release_item(previous, info)
    tag = "v" + info["CFBundleShortVersionString"]
    notes = sparkle_notes(changes)
    feed = previous
    if description.text != notes:
        description.text = notes
        ET.register_namespace("sparkle", NAMESPACE)
        target = OUT / "appcast.xml"
        ET.ElementTree(root).write(target, encoding="utf-8", xml_declaration=True)
        run_signer(key_args, target, secret=secret)
        run_signer(key_args, "--verify", target, secret=secret)
        feed = target.read_bytes()
        if ET.tostring(ET.fromstring(feed)) != ET.tostring(root):
            raise SystemExit("Signing changed the appcast content.")
    if not publish:
        print("Verified release notes without publishing.")
        return
    release = api("releases/latest")
    url = enclosure.get("url")
    assets = [a for a in release["assets"] if a["browser_download_url"] == url]
    if release["tag_name"] != tag or len(assets) != 1:
        raise SystemExit("Latest release and signed package do not match.")
    with tempfile.TemporaryDirectory() as directory:
        package = Path(directory) / "Continuum.pkg"
        download(url, package)
        digest = "sha256:" + hashlib.sha256(package.read_bytes()).hexdigest()
        length = str(package.stat().st_size)
        if digest != assets[0]["digest"] or length != enclosure.get("length"):
            raise SystemExit("Published package differs from the signed release.")
        signature = enclosure.get(f"{{{NAMESPACE}}}edSignature")
        run_signer(key_args, "--verify", package, signature, secret=secret)
        check_package(info, package)
    sha = output("git", "rev-parse", "HEAD")
    if sha != os.environ.get("GITHUB_SHA") or api("commits/main")["sha"] != sha:
        raise SystemExit("Release notes must use the latest commit on main.")
    if (release["body"] or "").strip() != changes:
        updated = api(
            f"releases/{release['id']}", "--method", "PATCH", "-f", "body=" + changes
        )
        if updated["body"].strip() != changes:
            raise SystemExit("Release notes verification failed.")
    if feed != previous:
        promote_feed(sha, tag, feed)


def publish(tag, version, notes, files, *, sparkle=None):
    sha = output("git", "rev-parse", "HEAD")
    if os.environ.get("GITHUB_SHA", sha) != sha or api("commits/main")["sha"] != sha:
        raise SystemExit("Release must use the latest commit on main.")
    if output("git", "status", "--porcelain"):
        raise SystemExit("Release requires a clean checkout.")
    refs = api(f"git/matching-refs/tags/{tag}")
    if any(ref["ref"] == f"refs/tags/{tag}" for ref in refs):
        raise SystemExit(f"Tag {tag} already exists.")
    releases = api("releases?per_page=100", "--paginate", "--slurp")
    if any(r["tag_name"] == tag for page in releases for r in page):
        raise SystemExit(f"Review the existing {tag} release before retrying.")

    feed = None
    if sparkle:
        info, changes, secret = sparkle
        package = OUT / f"Continuum-{version}-arm64.pkg"
        feed = prepare_feed(info, package, changes, secret)
        files = [*files, package]

    subprocess.run(
        [
            "gh",
            "release",
            "create",
            tag,
            "--repo",
            REPO,
            "--draft",
            "--target",
            sha,
            "--title",
            f"Continuum {version}",
            "--notes-file",
            notes,
            *files,
        ],
        check=True,
    )
    release_id = output(
        "gh",
        "release",
        "view",
        tag,
        "--repo",
        REPO,
        "--json",
        "databaseId",
        "--jq",
        ".databaseId",
    )
    path = f"releases/{release_id}"
    draft = api(path)
    expected = {
        f.name: "sha256:" + hashlib.sha256(f.read_bytes()).hexdigest() for f in files
    }
    if (
        not draft["draft"]
        or draft["tag_name"] != tag
        or draft["target_commitish"] != sha
        or draft["body"].strip() != notes.read_text().strip()
        or {a["name"]: a["digest"] for a in draft["assets"]} != expected
    ):
        raise SystemExit("Draft verification failed. Review it on GitHub.")

    release = api(
        path, "--method", "PATCH", "-F", "draft=false", "-f", "make_latest=true"
    )
    print(release["html_url"], flush=True)
    if release["draft"] or api(f"git/ref/tags/{tag}")["object"]["sha"] != sha:
        raise SystemExit("Check the published release and tag.")
    with tempfile.TemporaryDirectory() as folder:
        for file in files:
            url = f"https://github.com/{REPO}/releases/download/{tag}/{file.name}"
            dest = Path(folder) / file.name
            download(url, dest)
            if dest.read_bytes() != file.read_bytes():
                raise SystemExit(f"Public download differs: {file.name}")
            print(f"Verified {url}")
    if feed is not None:
        promote_feed(sha, tag, feed)


def require_release_runner():
    if (
        os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted"
        or os.environ.get("GITHUB_REPOSITORY") != REPO
        or os.environ.get("GITHUB_REF") != "refs/heads/main"
        or os.environ.get("GITHUB_WORKFLOW") != "Release"
        or not os.environ.get("CONTINUUM_CI_RUN_ID", "").isdecimal()
    ):
        raise SystemExit("Use the GitHub Release workflow after CI passes.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--publish", action="store_true")
    parser.add_argument("--notes-only", action="store_true")
    parser.add_argument(
        "--sparkle",
        action="store_true",
        help="Include the PKG and update the signed feed after verification",
    )
    args = parser.parse_args()
    require_release_runner()
    secret = os.environ.pop("SPARKLE_PRIVATE_KEY", "").strip() or None
    info = plistlib.loads((ROOT / "packaging/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    if not re.fullmatch(r"\d+\.\d+\.\d+", version) or not build.isdecimal():
        raise SystemExit("Invalid version or build number.")
    tag = f"v{version}"
    changes = (ROOT / f"docs/releases/{version}.md").read_text().strip()
    if not changes:
        raise SystemExit("Release notes cannot be empty.")
    OUT.mkdir(parents=True, exist_ok=True)
    notes = OUT / "notes.md"
    notes.write_text(changes + "\n")
    if args.notes_only:
        if not args.sparkle:
            parser.error("--notes-only requires --sparkle")
        refresh_notes(info, changes, secret, publish=args.publish)
        return
    dmg = OUT / f"Continuum-{version}-arm64.dmg"
    checksum = OUT / f"{dmg.name}.sha256"
    expected = hashlib.sha256(dmg.read_bytes()).hexdigest()
    if checksum.read_text().strip() != f"{expected}  {dmg.name}":
        raise SystemExit("DMG checksum mismatch.")
    print(f"{tag} ({build}) SHA-256 {expected}", flush=True)
    if args.sparkle and not args.publish:
        key_args = verify_signer(secret)
        # Exercise the real signing key without generating a distributable update.
        with tempfile.TemporaryDirectory() as folder:
            probe = Path(folder) / "probe.bin"
            probe.write_bytes(os.urandom(32))
            signature = run_signer(key_args, "-p", probe, secret=secret)
            run_signer(key_args, "--verify", probe, signature, secret=secret)
        print("Verified existing appcast and Sparkle signing round trip.")
    if args.publish:
        sparkle = (info, changes, secret) if args.sparkle else None
        publish(tag, version, notes, [dmg, checksum], sparkle=sparkle)


if __name__ == "__main__":
    main()
