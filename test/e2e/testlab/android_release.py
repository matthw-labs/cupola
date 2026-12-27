"""What only a release build shows on Android: a widget's tap that is dropped.

~~~bash
python3 test/e2e/testlab/android_release.py            # build it, then check
python3 test/e2e/testlab/android_release.py --no-build # what is in build/android
~~~

From 3.50 Flutter drops a link that no filter of the manifest declares, unless
the app itself is what started the activity. Debug and profile builds skip the
check, so no journey can see it: a widget's tap worked everywhere but on
people's phones. This builds the arm64 package the way a release does, signs it
with the debug key, installs it on the testlab's emulator and sends the link a
widget sends, with the app open and with the app closed.

It needs no lab: the app is walked into its demo home, by the words on screen.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as xml
from pathlib import Path

import android_emulator
import testlab

PACKAGE = "com.matthwlabs.cupola"
BUILT = testlab.REPO_ROOT / "build" / "android" / "arm64-v8a.apk"
DUMP = "/sdcard/cupola-testlab.xml"

#: What a widget sends: the link, to this activity by name.
TAP = (
    f"am start -n {PACKAGE}/.MainActivity -a android.intent.action.VIEW "
    "-d 'cupola://open?to=%2Factivity'"
)


class Phone:
    def __init__(self, serial: str) -> None:
        self.serial = serial

    def shell(self, command: str) -> str:
        return android_emulator.adb("shell", command, serial=self.serial)

    def words(self) -> list[tuple[str, tuple[int, int]]]:
        """What the screen says, each with the middle of where it says it."""
        text = self.shell(
            f"rm -f {DUMP}; uiautomator dump {DUMP} >/dev/null 2>&1; cat {DUMP}"
        )
        found = []
        for node in xml.fromstring(text).iter("node"):
            said = node.get("content-desc") or node.get("text") or ""
            left, top, right, bottom = map(
                int, re.findall(r"\d+", node.get("bounds", "0,0,0,0"))
            )
            if said:
                found.append((said, ((left + right) // 2, (top + bottom) // 2)))
        return found

    def see(self, start: str, seconds: float = 30) -> tuple[int, int]:
        """Wait for something on screen that starts with [start]."""
        deadline = time.monotonic() + seconds
        words: list[str] = []
        while time.monotonic() < deadline:
            try:
                found = self.words()
            except (testlab.LabError, xml.ParseError):
                # The screen was moving: there is nothing to read until it stops.
                found = []
            for said, middle in found:
                if said.startswith(start):
                    return middle
            words = [said for said, _ in found] or words
            time.sleep(1)
        raise testlab.LabError(f"never saw {start!r}. The screen says: {words}")

    def tap(self, start: str) -> None:
        x, y = self.see(start)
        self.shell(f"input tap {x} {y}")


def signed(folder: Path) -> Path:
    tools = sorted((android_emulator.sdk() / "build-tools").iterdir())[-1]
    aligned, package = folder / "aligned.apk", folder / "signed.apk"
    subprocess.run(
        [str(tools / "zipalign"), "-f", "-p", "4", str(BUILT), str(aligned)],
        check=True,
    )
    subprocess.run(
        [
            str(tools / "apksigner"),
            "sign",
            *("--ks", str(Path.home() / ".android" / "debug.keystore")),
            # Android's own debug key, the same on every machine.
            *("--ks-pass", "pass:android"),
            *("--out", str(package), str(aligned)),
        ],
        check=True,
        capture_output=True,
    )
    return package


def check(phone: Phone) -> None:
    phone.shell(f"monkey -p {PACKAGE} -c android.intent.category.LAUNCHER 1")
    phone.tap("Explore a demo home")
    phone.tap("Discover\n")
    phone.see("Browse by")
    phone.shell("input keyevent KEYCODE_HOME")
    phone.shell(TAP)
    phone.see("Show")
    print("ok: with the app open from its icon, the tap opens its page")

    # The demo lives in memory, so a closed app is one nobody has opened: the
    # tap must still start it, and not on an error.
    phone.shell(f"am force-stop {PACKAGE}")
    phone.shell(TAP)
    phone.see("Set up a service")
    print("ok: with the app closed, the tap starts it")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--no-build", action="store_true")
    arguments = parser.parse_args()
    try:
        serial = android_emulator.testlab_emulator()
        if not arguments.no_build:
            subprocess.run(
                ["scripts/build_android.sh", "apk-arm64"],
                cwd=testlab.REPO_ROOT,
                check=True,
            )
        android_emulator.uninstall(PACKAGE, serial)
        try:
            with tempfile.TemporaryDirectory() as folder:
                android_emulator.adb(
                    "install", str(signed(Path(folder))), serial=serial, timeout=300
                )
            check(Phone(serial))
        finally:
            android_emulator.uninstall(PACKAGE, serial)
        return 0
    except (testlab.LabError, subprocess.CalledProcessError) as error:
        print(f"android_release: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
