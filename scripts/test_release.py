"""Test release ordering without GitHub credentials or network access."""

import base64
import hashlib
import os
import plistlib
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import github_release as release
from sign_update import check_distribution


class ReleaseTests(unittest.TestCase):
    def test_installer_distribution(self):
        info = plistlib.loads((release.ROOT / "packaging/Info.plist").read_bytes())
        version = info["CFBundleShortVersionString"]
        template = (release.ROOT / "packaging/Distribution.xml").read_text()
        product = template.replace(
            ">ContinuumCore.pkg</pkg-ref>",
            f' version="{version}">#ContinuumCore.pkg</pkg-ref>',
        )
        with tempfile.TemporaryDirectory() as directory:
            expanded = Path(directory)
            manifest = expanded / "Distribution"
            manifest.write_text(product)
            check_distribution(info, expanded)
            for before, after in (
                ('hostArchitectures="arm64"', 'hostArchitectures="x86_64"'),
                ('require-scripts="false"', 'require-scripts="true"'),
                (f'min="{info["LSMinimumSystemVersion"]}"', 'min="0.0"'),
                ('choice="continuum"', 'choice="missing"'),
                ('id="com.edward.continuum.pkg"', 'id="wrong"'),
                (f'version="{version}"', 'version="0.0.0"'),
                ("#ContinuumCore.pkg", "#Other.pkg"),
            ):
                with self.subTest(before=before):
                    self.assertIn(before, product)
                    manifest.write_text(product.replace(before, after))
                    with self.assertRaisesRegex(SystemExit, "installer distribution"):
                        check_distribution(info, expanded)

    def test_sparkle_notes(self):
        notes = release.sparkle_notes(
            "## 本次更新\n\n- 合盖\n\n## What changed\n\n- Timer"
        )
        self.assertEqual(notes, "本次更新\n\n- 合盖\n\nWhat changed\n\n- Timer")

    def test_notes_refresh(self):
        info = {
            "CFBundleIdentifier": "com.edward.continuum",
            "CFBundleShortVersionString": "1.0.0",
            "CFBundleVersion": "42",
        }
        url = f"https://github.com/{release.REPO}/releases/download/v1.0.0/Continuum-1.0.0-arm64.pkg"
        feed = f"""<rss xmlns:sparkle="{release.NAMESPACE}"><channel>
            <sparkle:bundleIdentifier>com.edward.continuum</sparkle:bundleIdentifier>
            <item><sparkle:version>42</sparkle:version>
              <sparkle:shortVersionString>1.0.0</sparkle:shortVersionString>
              <description sparkle:format="plain-text">Old</description>
              <enclosure url="{url}" length="3" sparkle:installationType="package" sparkle:edSignature="original"/>
            </item></channel></rss>""".encode()
        for bad in (feed.replace(b"42", b"41"), feed.replace(b"arm64", b"other")):
            with self.assertRaises(SystemExit):
                release.current_release_item(bad, info)

        asset = {"browser_download_url": url, "digest": "invalid"}
        latest = {"id": 7, "tag_name": "v1.0.0", "assets": [asset], "body": "Old"}
        changes = "## 本次更新\n\n- A & B"
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            current = root / release.FEED
            current.parent.mkdir()
            current.write_bytes(feed)
            with (
                patch.dict(os.environ, GITHUB_SHA="head"),
                patch.object(release, "ROOT", root),
                patch.object(release, "OUT", root),
                patch.object(release, "output", return_value="head"),
                patch.object(release, "run_signer") as sign,
                patch.object(release, "check_package"),
                patch.object(release, "api") as api,
                patch.object(release, "promote_feed") as promote,
                patch.object(
                    release, "download", lambda _, path: path.write_bytes(b"pkg")
                ),
            ):
                release.refresh_notes(info, changes, "test", publish=False)
                api.assert_not_called()
                api.return_value = latest
                with self.assertRaisesRegex(SystemExit, "package differs"):
                    release.refresh_notes(info, changes, "test", publish=True)
                promote.assert_not_called()
                api.assert_called_once_with("releases/latest")
                asset["digest"] = "sha256:" + hashlib.sha256(b"pkg").hexdigest()
                api.side_effect = [latest, {"sha": "head"}, {"body": changes}]
                release.refresh_notes(info, changes, "test", publish=True)
                api.assert_called_with(
                    "releases/7", "--method", "PATCH", "-f", "body=" + changes
                )
                self.assertEqual(sign.call_args.args[-1], "original")
                promote.assert_called_once()
                head, tag, updated = promote.call_args.args
                self.assertEqual((head, tag), ("head", "v1.0.0"))
                before, old, _ = release.current_release_item(feed, info)
                after, new, _ = release.current_release_item(updated, info)
                self.assertEqual(new.text, "本次更新\n\n- A & B")
                old.text = new.text
                self.assertEqual(
                    release.ET.tostring(before), release.ET.tostring(after)
                )
                self.assertEqual(current.read_bytes(), feed)

    def test_upgrade_guards(self):
        info = plistlib.loads((release.ROOT / "packaging/Info.plist").read_bytes())
        feed = (release.ROOT / release.FEED).read_bytes()
        newer = dict(info, CFBundleVersion=str(int(info["CFBundleVersion"]) + 1))
        release.check_upgrade(newer, info, feed)
        with self.assertRaisesRegex(SystemExit, "Increment"):
            release.check_upgrade(info, info, feed)
        with self.assertRaisesRegex(SystemExit, "SUPublicEDKey"):
            release.check_upgrade(dict(newer, SUPublicEDKey="wrong"), info, feed)

    def test_release_runner_requires_hosted_ci(self):
        with patch.dict("os.environ", {}, clear=True):
            with self.assertRaises(SystemExit):
                release.require_release_runner()
            os.environ.update(
                RUNNER_ENVIRONMENT="github-hosted",
                GITHUB_REPOSITORY=release.REPO,
                GITHUB_REF="refs/heads/main",
                GITHUB_WORKFLOW="Release",
            )
            with self.assertRaises(SystemExit):
                release.require_release_runner()
            os.environ["CONTINUUM_CI_RUN_ID"] = "123"
            release.require_release_runner()

    def test_missing_secret(self):
        with (
            patch.dict("os.environ", GITHUB_ACTIONS="true"),
            self.assertRaisesRegex(SystemExit, "SPARKLE_PRIVATE_KEY"),
        ):
            release.verify_signer(None)

    def test_concurrent_commit(self):
        with patch.object(release, "api", return_value={"sha": "new"}) as api:
            with self.assertRaisesRegex(SystemExit, "main changed"):
                release.promote_feed("old", "v1", b"feed")
            api.assert_called_once_with("commits/main")

    def simulate(self, corrupt):
        with tempfile.TemporaryDirectory() as folder:
            directory = Path(folder)
            notes = directory / "notes.md"
            notes.write_text("Notes")
            dmg = directory / "Continuum-1.0.0-arm64.dmg"
            checksum = directory / (dmg.name + ".sha256")
            package = dmg.with_suffix(".pkg")
            assets = [dmg, checksum, package]
            for asset in assets:
                asset.write_text(asset.name)
            draft = {
                "draft": True,
                "tag_name": "v1.0.0",
                "target_commitish": "head",
                "body": "Notes",
                "assets": [
                    {
                        "name": a.name,
                        "digest": "sha256:"
                        + hashlib.sha256(a.read_bytes()).hexdigest(),
                    }
                    for a in assets
                ],
            }
            downloaded = []

            def command(args, **kwargs):
                if args[0] == "gh":
                    self.assertEqual(args[:3], ["gh", "release", "create"])
                    self.assertEqual(args[-3:], assets)
                    return
                self.assertEqual(args[0], "curl")
                dest = args[-1]
                dest.write_text(
                    "corrupt" if corrupt and dest.name == package.name else dest.name
                )
                downloaded.append(dest.name)

            feed = b"signed feed"
            encoded = base64.b64encode(feed).decode("ascii")
            responses = [
                {"sha": "head"},
                [],
                [[]],
                draft,
                {"draft": False, "html_url": "mock release"},
                {"object": {"sha": "head"}},
                {"sha": "head"},
                {"commit": {"sha": "commit"}},
                {"content": encoded},
            ]
            with (
                patch("builtins.print"),
                patch.dict("os.environ", GITHUB_SHA="head"),
                patch.object(release, "OUT", directory),
                patch.object(
                    release, "output", side_effect=["head", "", "123", "old-blob"]
                ),
                patch.object(release, "api", side_effect=responses) as api,
                patch.object(release, "prepare_feed", return_value=feed),
                patch.object(release.subprocess, "run", side_effect=command),
            ):

                def publish():
                    release.publish(
                        "v1.0.0",
                        "1.0.0",
                        notes,
                        [dmg, checksum],
                        sparkle=({}, "changes", None),
                    )

                if corrupt:
                    with self.assertRaisesRegex(SystemExit, "Public download differs"):
                        publish()
                    self.assertFalse(
                        any("PUT" in call.args for call in api.call_args_list)
                    )
                else:
                    publish()
                    put = api.call_args_list[-2].args
                    self.assertEqual(put[0], "contents/updates/appcast.xml")
                    self.assertIn("sha=old-blob", put)
                    self.assertIn("content=" + encoded, put)
                self.assertEqual(downloaded, [a.name for a in assets])

    def test_verified_package_published(self):
        self.simulate(False)

    def test_corrupt_package_blocks_feed(self):
        self.simulate(True)


if __name__ == "__main__":
    unittest.main()
