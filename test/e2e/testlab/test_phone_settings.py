"""A phone is set to what somebody needs, and to nothing the last one needed.

Run with the others by `test/tool/testlab_address_guard_test.dart`.
"""

from __future__ import annotations

import subprocess
import unittest
from unittest import mock

import android_emulator
import personas
import phone_settings
import talkback
import testlab

EMULATOR = "emulator-5556"
SIMULATOR = "A894F8BE-0000-0000-0000-000000000000"


class PhoneSettings(unittest.TestCase):
    def setUp(self) -> None:
        self.asked: list[str] = []
        for target, name, replacement in (
            (android_emulator, "adb", self.adb),
            (talkback, "show_what_it_says", self.captions),
            (subprocess, "run", self.run_simctl),
        ):
            patch = mock.patch.object(target, name, replacement)
            patch.start()
            self.addCleanup(patch.stop)

    def adb(self, *arguments: str, serial: str = "", timeout: float = 0) -> str:
        self.assertEqual(serial, EMULATOR)
        self.asked.append(" ".join(arguments))
        return ""

    def captions(self, serial: str) -> None:
        self.asked.append("captions")

    def run_simctl(self, command: list[str], **_: object) -> mock.Mock:
        self.asked.append(" ".join(command))
        return mock.Mock(returncode=0)

    def holds(self) -> dict[str, str]:
        """What the phone is left with by everything asked of it so far."""
        held: dict[str, str] = {}
        for line in self.asked:
            words = line.split()
            if "delete" in words:
                held.pop(words[-1], None)
            elif {"put", "write", "ui"} & set(words):
                held[words[-3] if "-bool" in words else words[-2]] = words[-1]
        return held

    def test_what_the_last_one_needed_is_undone(self) -> None:
        for device, settings in (
            (EMULATOR, phone_settings.SETTINGS),
            (SIMULATOR, phone_settings.SETTINGS[:-1]),
        ):
            with self.subTest(device):
                self.asked.clear()
                phone_settings.put(device)
                as_it_comes = self.holds()
                phone_settings.put(device, settings)
                for key, value in self.holds().items():
                    self.assertNotEqual(value, as_it_comes.get(key), key)
                phone_settings.put(device)
                self.assertEqual(self.holds(), as_it_comes)

    def test_talkback_is_off_while_its_settings_are_walked(self) -> None:
        phone_settings.put(EMULATOR, (phone_settings.SPOKEN,))
        walked = self.asked.index("captions")
        self.assertIn(
            "shell settings put secure accessibility_enabled 0", self.asked[:walked]
        )
        self.assertEqual(
            self.asked[-1], "shell settings put secure accessibility_enabled 1"
        )

    def test_the_simulator_has_no_voice(self) -> None:
        with self.assertRaisesRegex(testlab.LabError, "no VoiceOver"):
            phone_settings.put(SIMULATOR, (phone_settings.SPOKEN,))
        self.assertEqual(self.asked, [])

    def test_a_setting_nobody_knows_is_refused(self) -> None:
        with self.assertRaisesRegex(testlab.LabError, "no phone setting"):
            phone_settings.put(EMULATOR, ("larger-text",))
        self.assertEqual(self.asked, [])

    def test_every_persona_can_have_their_phone(self) -> None:
        for name in personas.names():
            persona = personas.load(name)
            with self.subTest(name):
                phone_settings.put(
                    EMULATOR if persona.phone == "android" else SIMULATOR,
                    persona.settings,
                )


if __name__ == "__main__":
    unittest.main()
