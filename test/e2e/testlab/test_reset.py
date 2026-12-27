"""What a reset does with what no snapshot holds: Dockge's own Docker, and sockets.

Run with the others by `test/tool/testlab_address_guard_test.dart`.
"""

from __future__ import annotations

import contextlib
import os
import socket
import sqlite3
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import testlab


class Reset(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name).resolve()
        self.state = root / "state"
        snapshots = root / "snapshots"
        (snapshots / "golden").mkdir(parents=True)
        (snapshots / "golden" / "seeded").write_text("golden")
        self.state.mkdir()
        (self.state / "left-behind").write_text("a run")

        #: What happened, in order.
        self.seen: list[str] = []
        self.volumes = "lab_cupola-dind\n"
        self.refused = False
        for name, value in {
            "LAB_ROOT": root,
            "STATE_ROOT": self.state,
            "SNAPSHOT_ROOT": snapshots,
            "require_safe_state_root": lambda: None,
            "reset_source": lambda name: snapshots / name,
            "export_world": lambda: None,
            "compose_down": lambda: self.seen.append("down"),
            "compose_up": lambda: self.seen.append("up"),
            "run": self.docker,
        }.items():
            patch = mock.patch.object(testlab, name, value)
            patch.start()
            self.addCleanup(patch.stop)

    def docker(self, command: list[str], **_: object) -> object:
        self.assertEqual(command[:2], ["docker", "volume"])
        if command[2] == "ls":
            self.assertIn(
                f"label=com.docker.compose.project={testlab.PROJECT}", command
            )
            return subprocess.CompletedProcess(command, 0, self.volumes, "")
        if self.refused:
            raise testlab.LabError("the volume is in use")
        self.seen.append(" ".join(command[2:]))
        return subprocess.CompletedProcess(command, 0, "", "")

    def test_dockges_disk_goes_while_the_containers_are_down(self) -> None:
        testlab.reset()
        self.assertEqual(self.seen, ["down", "rm lab_cupola-dind", "up"])
        self.assertEqual([path.name for path in self.state.iterdir()], ["seeded"])

    def test_a_house_without_dockge_has_nothing_to_empty(self) -> None:
        self.volumes = ""
        testlab.reset()
        self.assertEqual(self.seen, ["down", "up"])

    def test_a_house_left_down_is_emptied_all_the_same(self) -> None:
        testlab.reset(leave_down=True)
        self.assertEqual(self.seen, ["down", "rm lab_cupola-dind"])

    def test_a_socket_or_a_pipe_left_behind_refuses_nothing(self) -> None:
        service = self.state / "qbittorrent"
        service.mkdir()
        # A socket's whole path is short by rule, so it is made from its folder.
        before = os.getcwd()
        self.addCleanup(os.chdir, before)
        os.chdir(service)
        with socket.socket(socket.AF_UNIX) as left:
            left.bind("ipc-socket")
        os.mkfifo("pipe")
        os.chdir(before)
        testlab.reset()
        self.assertEqual([path.name for path in self.state.iterdir()], ["seeded"])

    def test_an_old_snapshot_sends_no_arr_to_its_catalogue(self) -> None:
        folder = testlab.SNAPSHOT_ROOT / "golden" / "radarr-4k"
        folder.mkdir()
        with contextlib.closing(sqlite3.connect(folder / "radarr.db")) as db, db:
            db.execute("CREATE TABLE ScheduledTasks (TypeName, LastExecution)")
            db.executemany(
                "INSERT INTO ScheduledTasks VALUES (?, '2026-12-24')",
                [
                    ("NzbDrone.Core.Movies.Commands.RefreshMovieCommand",),
                    ("NzbDrone.Core.Download.RefreshMonitoredDownloadsCommand",),
                ],
            )
        testlab.reset()
        restored = self.state / "radarr-4k" / "radarr.db"
        with contextlib.closing(sqlite3.connect(restored)) as db:
            last = [row[0][:4] for row in db.execute(
                "SELECT LastExecution FROM ScheduledTasks ORDER BY rowid"
            )]
        # The library waits for good; the queue is still read every minute.
        self.assertEqual(last, ["2099", "2026"])

    def test_a_disk_that_stays_is_said_and_the_lab_comes_back(self) -> None:
        self.refused = True
        with self.assertRaises(testlab.LabError):
            testlab.reset()
        self.assertEqual(self.seen, ["down", "up"])


if __name__ == "__main__":
    unittest.main()
