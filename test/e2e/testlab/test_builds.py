"""What a run leaves in Flutter's cache: nothing of its own.

Run with the others by `test/tool/testlab_address_guard_test.dart`.
"""

from __future__ import annotations

import os
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

import app_config
import testlab


class Builds(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.cache = Path(folder.name) / ".dart_tool" / "flutter_build"
        self.cache.mkdir(parents=True)
        patch = mock.patch.object(testlab, "REPO_ROOT", Path(folder.name))
        patch.start()
        self.addCleanup(patch.stop)

    def build(self, name: str, hours: float = 0) -> None:
        (self.cache / name).mkdir()
        (self.cache / name / "app.dill").write_text("150 MB")
        then = time.time() - hours * 60 * 60
        os.utime(self.cache / name, (then, then))

    def left(self) -> list[str]:
        return sorted(path.name for path in self.cache.iterdir())

    def test_a_run_takes_its_own_away_and_leaves_the_others(self) -> None:
        self.build("somebody's")
        with app_config.keeping_no_build():
            self.build("the run's")
        self.assertEqual(self.left(), ["somebody's"])

    def test_a_run_that_fails_does_too(self) -> None:
        with self.assertRaises(KeyboardInterrupt):
            with app_config.keeping_no_build():
                self.build("the run's")
                raise KeyboardInterrupt
        self.assertEqual(self.left(), [])

    def test_what_a_stopped_run_left_goes_after_a_day(self) -> None:
        self.build("yesterday's", hours=30)
        self.build("this morning's", hours=3)
        with app_config.keeping_no_build():
            self.assertEqual(self.left(), ["this morning's"])

    def test_a_checkout_that_never_built_has_nothing_to_tidy(self) -> None:
        self.cache.rmdir()
        with app_config.keeping_no_build():
            pass


if __name__ == "__main__":
    unittest.main()
