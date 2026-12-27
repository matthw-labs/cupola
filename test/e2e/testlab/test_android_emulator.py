"""Which device the lab may write to, when a phone hangs off the same cable.

Run with the others by `test/tool/testlab_address_guard_test.dart`.
"""

from __future__ import annotations

import contextlib
import unittest
from pathlib import Path
from unittest import mock

import android_emulator
import testlab

DEVICES = (
    "List of devices attached\n"
    "R5CX1234567\tdevice\n"
    "192.168.1.50:5555\tdevice\n"
    "emulator-5554\tdevice\n"
    "emulator-5556\tdevice\n"
    "emulator-5558\toffline\n"
)


class Emulator(unittest.TestCase):
    def setUp(self) -> None:
        self.names = {
            "emulator-5554": "Somebody_Elses",
            "emulator-5556": android_emulator.AVD,
        }
        self.asked: list[tuple[str, ...]] = []
        self.push_fails = False
        patch = mock.patch.object(android_emulator, "adb", self.adb)
        patch.start()
        self.addCleanup(patch.stop)

    def adb(self, *arguments: str, serial: str = "", timeout: float = 0) -> str:
        self.asked.append((serial, *arguments))
        if arguments == ("devices",):
            return DEVICES
        if arguments == ("emu", "avd", "name"):
            return f"{self.names[serial]}\nOK\n"
        if arguments[0] == "push" and self.push_fails:
            raise testlab.LabError("no room")
        return ""

    def test_it_is_found_by_its_name(self) -> None:
        self.assertEqual(android_emulator.testlab_emulator(), "emulator-5556")

    def test_nothing_else_will_do(self) -> None:
        self.names["emulator-5556"] = "Another"
        with self.assertRaisesRegex(testlab.LabError, "is not on"):
            android_emulator.testlab_emulator()

    def test_a_phone_is_not_even_asked_its_name(self) -> None:
        android_emulator.testlab_emulator()
        self.assertEqual(
            {serial for serial, *_ in self.asked},
            {"", "emulator-5554", "emulator-5556"},
        )

    def test_the_lab_s_secrets_leave_with_the_run(self) -> None:
        for failure in (False, True):
            self.asked.clear()
            self.push_fails = failure
            with contextlib.suppress(testlab.LabError):
                with android_emulator.holding(Path("state"), "emulator-5556"):
                    raise testlab.LabError("the run failed")
            self.assertEqual(
                self.asked[-1],
                ("emulator-5556", "shell", "rm", "-rf", android_emulator.STATE),
            )


if __name__ == "__main__":
    unittest.main()
