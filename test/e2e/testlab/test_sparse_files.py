"""What a snapshot does with an empty disk: keeps it whole, and keeps it empty.

Run with the others by `test/tool/testlab_address_guard_test.dart`.
"""

from __future__ import annotations

import os
import tempfile
import unittest
from pathlib import Path

import sparse_files

MB = 1024 * 1024


class SparseFiles(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)

    def disk(self, name: str, size: int, written: dict[int, bytes]) -> Path:
        path = self.folder / name
        with path.open("wb") as handle:
            handle.truncate(size)
            for at, what in written.items():
                handle.seek(at)
                handle.write(what)
        return path

    def test_an_empty_disk_is_copied_without_filling_it(self) -> None:
        size = 4096 * MB
        given = self.disk("disk.raw", size, {0: b"boot", 3000 * MB + 7: b"data"})
        taken = self.folder / "copy.raw"
        sparse_files.copy(str(given), str(taken))
        self.assertEqual(taken.stat().st_size, size)
        self.assertLess(taken.stat().st_blocks * 512, 64 * MB)
        with taken.open("rb") as handle:
            self.assertEqual(handle.read(4), b"boot")
            handle.seek(3000 * MB + 7)
            self.assertEqual(handle.read(4), b"data")
        self.assertEqual(sparse_files.digest(given), sparse_files.digest(taken))

    def test_zeros_written_and_a_hole_are_the_same_file(self) -> None:
        hole = self.disk("hole", 5 * MB + 3, {2 * MB: b"x"})
        written = self.folder / "written"
        written.write_bytes(hole.read_bytes())
        self.assertEqual(sparse_files.digest(hole), sparse_files.digest(written))

    def test_a_change_is_seen_wherever_it_is(self) -> None:
        digests = {
            sparse_files.digest(self.disk(f"disk-{number}", size, written))
            for number, (size, written) in enumerate(
                [
                    (5 * MB, {}),
                    (5 * MB + 1, {}),
                    (5 * MB, {0: b"x"}),
                    (5 * MB, {3 * MB: b"x"}),
                    (5 * MB, {5 * MB - 1: b"x"}),
                    (0, {}),
                ]
            )
        }
        self.assertEqual(len(digests), 6)

    def test_a_plain_file_keeps_its_bytes_and_its_mode(self) -> None:
        given = self.folder / "key"
        given.write_bytes(os.urandom(MB + 11))
        given.chmod(0o600)
        taken = self.folder / "copy"
        sparse_files.copy(str(given), str(taken))
        self.assertEqual(given.read_bytes(), taken.read_bytes())
        self.assertEqual(taken.stat().st_mode & 0o777, 0o600)


if __name__ == "__main__":
    unittest.main()
