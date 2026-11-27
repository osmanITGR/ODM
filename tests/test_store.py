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


if __name__ == "__main__":
    unittest.main()
