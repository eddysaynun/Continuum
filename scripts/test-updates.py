#!/usr/bin/env python3
"""Run a disposable Sparkle client against a signed, loopback-only package feed."""

import argparse
import http.server
import plistlib
import shutil
import subprocess
import tempfile
import threading
import uuid
from pathlib import Path

from sign_update import ROOT, TOOLS, check_distribution, sign_feed


class FeedServer(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.server.requests.append(self.path)
        if self.path == "/appcast.xml":
            data = self.server.feed
        elif self.path == "/Continuum.pkg":
            data = self.server.package
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


def test(work, server, github):
    url = f"http://127.0.0.1:{server.server_port}"
    base = plistlib.loads((ROOT / "packaging/Info.plist").read_bytes())
    version = base["CFBundleShortVersionString"]
    name = f"Continuum-{version}-arm64"
    package = ROOT / "build" / (f"github/{name}.pkg" if github else f"{name}-local.pkg")
    server.package = package.read_bytes()
    subprocess.run(["pkgutil", "--expand-full", package, work / "expanded"], check=True)
    check_distribution(base, work / "expanded")
    payload = work / "expanded/ContinuumCore.pkg/Payload"
    contents = work / "Test.app/Contents"
    contents.mkdir(parents=True)
    original = payload / "Applications/Continuum.app/Contents"
    assert plistlib.loads((original / "Info.plist").read_bytes()) == base
    subprocess.run(
        ["ditto", original / "Frameworks", contents / "Frameworks"], check=True
    )
    executable = contents / "MacOS/Continuum"
    executable.parent.mkdir()
    subprocess.run(
        [
            "swiftc",
            "-swift-version",
            "6",
            "-F",
            contents / "Frameworks",
            "-Xlinker",
            "-rpath",
            "-Xlinker",
            "@executable_path/../Frameworks",
            ROOT / "Sources/ContinuumApp/UpdateController.swift",
            ROOT / "Tests/Sparkle/main.swift",
            "-o",
            executable,
        ],
        check=True,
    )
    # Never sign test updates with the distribution key.
    key = work / "seed"
    pubkey = subprocess.check_output([executable, "--key", key], text=True).strip()
    key_args = ["-f", key]
    feed = work / "appcast.xml"
    identifier = "com.edward.continuum.test." + uuid.uuid4().hex
    info = dict(
        base,
        CFBundleIdentifier=identifier,
        SUFeedURL=url + "/appcast.xml",
        SUPublicEDKey=pubkey,
        NSAppTransportSecurity={"NSAllowsLocalNetworking": True},
    )
    sig = sign_feed(
        info,
        package,
        url + "/Continuum.pkg",
        feed,
        ["-f", "-"] if github else key_args,
        "Local smoke test",
        secret=key.read_text() if github else None,
    )
    signed = feed.read_bytes()
    cache = Path.home() / "Library/Caches" / identifier
    build = int(info["CFBundleVersion"])

    def run(label, expected, *flags, current=build - 1, status=0, download=False):
        server.requests = []
        client = dict(info, CFBundleVersion=str(current))
        (contents / "Info.plist").write_bytes(plistlib.dumps(client))
        subprocess.run(
            ["codesign", "--force", "--sign", "-", contents.parent],
            check=True,
            stderr=subprocess.PIPE,
        )
        result = subprocess.run(
            [executable, *flags],
            check=False,
            capture_output=True,
            text=True,
            timeout=30,
        )
        print(label, result.stdout.strip(), server.requests, flush=True)
        assert result.returncode == status and expected in result.stdout, result.stderr
        if "--idle" in flags:
            assert not server.requests
            return
        assert "/appcast.xml" in server.requests
        assert ("/Continuum.pkg" in server.requests) == download

    try:
        server.feed = signed
        run("default", "automatic checks off", "--idle")
        subprocess.run(
            [
                "defaults",
                "write",
                identifier,
                "SUEnableAutomaticChecks",
                "-bool",
                "true",
            ],
            check=True,
        )
        run("legacy checks only", "automatic checks off", "--idle")
        # Verify that an empty signed channel works before the first public release.
        feed.write_bytes(
            signed[: signed.index(b"<item>")] + signed[signed.index(b"</channel>") :]
        )
        subprocess.run([TOOLS / "sign_update", *key_args, feed], check=True)
        server.feed = feed.read_bytes()
        run("empty feed", "no update")
        server.feed = signed
        run("manual confirmation", f"found {build} package")
        run("current", "no update", current=build)
        run("downgrade", "no update", current=build + 1)
        run("keep awake", "Continuum.Update 2", "--active", status=1)
        for label, before, after, expected in [
            ("wrong product", identifier.encode(), b"org.example.unrelated", "1000"),
            (
                "app only",
                b'installationType="package"',
                b'installationType="application"',
                "Continuum.Update 1",
            ),
        ]:
            feed.write_bytes(signed.replace(before, after))
            subprocess.run([TOOLS / "sign_update", *key_args, feed], check=True)
            server.feed = feed.read_bytes()
            run(label, expected, status=1)
        server.feed = signed.replace(b"Local smoke test", b"FAKED smoke test")
        run("tampered feed", "1000", status=1)
        server.feed = signed
        # Previous manual checks set the last-check date. Start a fresh scheduler cycle.
        subprocess.run(
            ["defaults", "delete", identifier], check=False, stderr=subprocess.DEVNULL
        )
        run("automatic", "download complete", "--auto", download=True)
        run("disable after relaunch", "automatic checks off", "--idle", "--disable")
        run("disabled after relaunch", "automatic checks off", "--idle")
        (downloaded,) = cache.rglob("*.pkg")
        assert downloaded.read_bytes() == server.package
        verify = [TOOLS / "sign_update", *key_args, "--verify", downloaded, sig]
        subprocess.run(verify, check=True)
        with downloaded.open("ab") as bad:
            bad.write(b"tamper")
        assert subprocess.run(verify, check=False, capture_output=True).returncode != 0
        print(
            "Downloaded PKG verified. Modified PKG rejected. No installation performed."
        )
    finally:
        shutil.rmtree(cache, ignore_errors=True)
        subprocess.run(
            ["defaults", "delete", identifier], check=False, stderr=subprocess.DEVNULL
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--github", action="store_true")
    args = parser.parse_args()
    with (
        tempfile.TemporaryDirectory() as directory,
        http.server.HTTPServer(("127.0.0.1", 0), FeedServer) as server,
    ):
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            test(Path(directory), server, args.github)
        finally:
            server.shutdown()
