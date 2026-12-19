"""The Microsoft Store build's differences from the GitHub ODM.exe."""

from __future__ import annotations

import os
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from odm import store, updater


class StoreBuildTests(unittest.TestCase):
    def test_a_source_run_is_not_the_store_build(self):
        with mock.patch.dict(os.environ, {"ODM_STORE": ""}):
            self.assertFalse(store.is_store_build())
            self.assertFalse(store.is_blocked("https://youtu.be/abc"))

    def test_declines_blocked_hosts(self):
        with mock.patch.dict(os.environ, {"ODM_STORE": "1"}):
            for url in (
                "https://www.youtube.com/watch?v=abc",
                "https://youtu.be/abc",
                "https://M.YouTube.com./shorts/abc",
                "https://rr1.googlevideo.com/videoplayback",
            ):
                self.assertTrue(store.is_blocked(url), url)

    def test_allows_other_hosts_and_lookalikes(self):
        with mock.patch.dict(os.environ, {"ODM_STORE": "1"}):
            for url in (
                "https://example.com/file.zip",
                "https://youtube.com.example.net/x",
                "https://notyoutube.com/x",
            ):
                self.assertFalse(store.is_blocked(url), url)

    def test_never_checks_github_for_updates(self):
        with mock.patch.dict(os.environ, {"ODM_STORE": "1"}):
            self.assertFalse(updater.should_check())


EXTENSION = Path(__file__).resolve().parents[1] / "extension"


class StoreExtensionTests(unittest.TestCase):
    """The extension bundled with the Store build does not ask for YouTube."""

    def setUp(self):
        import tempfile

        self._tmp = tempfile.TemporaryDirectory()
        self.dest = store.make_store_extension(EXTENSION, Path(self._tmp.name) / "ext")

    def tearDown(self):
        self._tmp.cleanup()

    def manifest(self):
        import json

        return json.loads((self.dest / "manifest.json").read_text(encoding="utf-8"))

    def test_the_source_extension_does_cover_youtube(self):
        # Otherwise the checks below would pass for the wrong reason.
        self.assertIn("youtube.com", (EXTENSION / "manifest.json").read_text(encoding="utf-8"))
        self.assertIn("store:omit-start", (EXTENSION / "content.js").read_text(encoding="utf-8"))

    def test_no_youtube_permission_or_content_script(self):
        manifest = self.manifest()
        everything = manifest["host_permissions"] + manifest["content_scripts"][0]["matches"]
        self.assertFalse([p for p in everything if "youtube" in p])

    def test_other_video_sites_and_the_bridge_stay(self):
        manifest = self.manifest()
        self.assertIn("http://127.0.0.1/*", manifest["host_permissions"])
        self.assertIn("*://*.facebook.com/*", manifest["content_scripts"][0]["matches"])

    def test_no_file_mentions_a_blocked_host(self):
        for path in self.dest.rglob("*"):
            if path.suffix in (".js", ".html", ".json"):
                text = path.read_text(encoding="utf-8").lower()
                for host in ("youtube", "youtu.be", "googlevideo"):
                    self.assertNotIn(host, text, path.name)

    def test_marked_blocks_are_removed_and_the_rest_kept(self):
        text = (self.dest / "content.js").read_text(encoding="utf-8")
        self.assertNotIn("store:omit", text)
        self.assertIn("function pageNamesOneVideo()", text)

    def test_a_leftover_mention_fails_the_build(self):
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / "src"
            src.mkdir()
            (src / "manifest.json").write_text('{"host_permissions": []}', encoding="utf-8")
            (src / "x.js").write_text('fetch("https://www.youtube.com/")', encoding="utf-8")
            with self.assertRaises(RuntimeError):
                store.make_store_extension(src, Path(tmp) / "out")


if __name__ == "__main__":
    unittest.main()
