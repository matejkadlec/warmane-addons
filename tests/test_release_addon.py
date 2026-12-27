"""Tests of scripts/release_addon.py, on the AddOns of this repository. Nothing is uploaded."""

import json
import os
import sys
import tempfile
import shutil
import unittest
import zipfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import release_addon  # noqa: E402

ADDONS = sorted(os.listdir(os.path.join(ROOT, "addons")))


def version_of(addon):
    return release_addon.read_toc(os.path.join(ROOT, "addons", addon, addon + ".toc"))["Version"]


class BuildTest(unittest.TestCase):
    def setUp(self):
        self.had_dist = os.path.isdir(os.path.join(ROOT, "dist"))

    def tearDown(self):
        if not self.had_dist:
            shutil.rmtree(os.path.join(ROOT, "dist"), ignore_errors=True)

    def test_every_addon_can_be_released(self):
        for addon in ADDONS:
            with self.subTest(addon):
                info = release_addon.build(ROOT, "%s-v%s" % (addon, version_of(addon)))
                with zipfile.ZipFile(os.path.join(ROOT, "dist", info["zip"])) as archive:
                    names = archive.namelist()
                self.assertEqual({name.split("/")[0] for name in names}, {addon})
                self.assertIn(addon + "/LICENSE", names)
                # Every file the .toc loads is in the zip
                with open(os.path.join(ROOT, "addons", addon, addon + ".toc"), encoding="utf-8-sig") as handle:
                    loaded = [line.strip().replace("\\", "/") for line in handle if line.strip() and not line.startswith("#")]
                for path in loaded:
                    self.assertIn("%s/%s" % (addon, path), names)
                self.assertNotIn("|", info["display_name"])

    def test_beta(self):
        info = release_addon.build(ROOT, "WOTLKChatCopy-v%s-beta" % version_of("WOTLKChatCopy"))
        self.assertEqual(info["release_type"], "beta")
        self.assertTrue(info["zip"].endswith("-beta.zip"))

    def test_wrong_tags(self):
        for tag in ("WOTLKChatCopy", "WOTLKChatCopy-v0.1", "WOTLKNothing-v1.0", "wotlkchatcopy-v1.2"):
            with self.subTest(tag), self.assertRaises(release_addon.ReleaseError):
                release_addon.build(ROOT, tag)

    def test_changelog(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "CHANGELOG.md")
            with open(path, "w", encoding="utf-8") as handle:
                handle.write("# Changelog\n\n## 1.10\n\n- Ten\n\n## 1.1\n\n- One\n\n## 1.0\n")
            self.assertEqual(release_addon.read_changelog(path, "1.1"), "- One")
            with self.assertRaises(release_addon.ReleaseError):
                release_addon.read_changelog(path, "1.0")


class UploadTest(unittest.TestCase):
    def test_nothing_goes_out_without_project_or_token(self):
        with tempfile.TemporaryDirectory() as root:
            os.makedirs(os.path.join(root, "dist"))
            for project_id, token in (("", "token"), ("123", "")):
                with open(os.path.join(root, "dist", "release.json"), "w", encoding="utf-8") as handle:
                    json.dump({"project_id": project_id}, handle)
                with self.subTest(project_id), self.assertRaises(release_addon.ReleaseError):
                    release_addon.check(root, token)

    def test_game_version(self):
        versions = [
            {"id": 1, "name": "3.3.5", "gameVersionTypeID": 1}, {"id": 2, "name": "3.3.5", "gameVersionTypeID": 517},
            {"id": 3, "name": "3.4.3", "gameVersionTypeID": 73713}
        ]
        self.assertEqual(release_addon.find_game_version(versions), 2)
        with self.assertRaises(release_addon.ReleaseError):
            release_addon.find_game_version(versions[2:])

    def test_multipart(self):
        body, content_type = release_addon.multipart({"displayName": "Příliš"}, "a.zip", b"PK\x00\xff")
        boundary = content_type.split("boundary=")[1].encode()
        parts = body.split(b"--" + boundary)
        self.assertEqual(json.loads(parts[1].split(b"\r\n\r\n")[1]), {"displayName": "Příliš"})
        self.assertEqual(parts[2].split(b"\r\n\r\n", 1)[1], b"PK\x00\xff\r\n")


if __name__ == "__main__":
    unittest.main()
