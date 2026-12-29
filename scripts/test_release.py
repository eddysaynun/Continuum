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


class ReleaseTests(unittest.TestCase):
    def test_sparkle_notes(self):
        notes = release.sparkle_notes(
            "## 本次更新\n\n- 合盖\n\n## What changed\n\n- Timer"
        )
        self.assertIn("未经 Apple 公证", notes)
        self.assertIn("No Developer ID signature", notes)
        self.assertTrue(notes.endswith("本次更新\n\n- 合盖\n\nWhat changed\n\n- Timer"))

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
