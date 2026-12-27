"""The voice of the testlab's Android phone: what TalkBack says, and the finger
it listens to.

~~~bash
python3 test/e2e/testlab/phone_settings.py --on android spoken   # TalkBack on
python3 test/e2e/testlab/talkback.py next        # one thing further
python3 test/e2e/testlab/talkback.py next 5
python3 test/e2e/testlab/talkback.py previous
python3 test/e2e/testlab/talkback.py press       # open or press where it is
python3 test/e2e/testlab/talkback.py look it.png # the screen, with what it said
~~~

Whoever plays somebody who listens to their phone moves with these and with
nothing else: no tap on what they can see. TalkBack writes what it says at the
foot of the screen, so a picture holds the words as they were spoken.

`adb shell input` is no use here. TalkBack hears the touches of the screen, and
those are not: the emulator's own console sends the ones it hears.
"""

from __future__ import annotations

import argparse
import re
import socket
import subprocess
import sys
import time
import xml.etree.ElementTree as ElementTree
from pathlib import Path

import android_emulator
import testlab

#: TalkBack, its own settings, and the way to the one that shows what it says.
PACKAGE = "com.google.android.marvin.talkback"
_SETTINGS = f"{PACKAGE}/com.android.talkback.TalkBackPreferencesActivity"
_WAY = ("Advanced settings", "Developer settings")
_CAPTIONS = "Display speech output"

#: Between two gestures: TalkBack takes a second one for part of the first.
_REST = 0.9


class Finger:
    """A finger on the emulator's glass, through its console."""

    def __init__(self, serial: str) -> None:
        port = int(serial.removeprefix("emulator-"))
        self._socket = socket.create_connection(("127.0.0.1", port), 5)
        self._lines = self._socket.makefile("rw")
        self._answer()
        token = Path.home() / ".emulator_console_auth_token"
        self._send(f"auth {token.read_text(encoding='utf-8').strip()}")

    def __enter__(self) -> Finger:
        return self

    def __exit__(self, *_: object) -> None:
        self._socket.close()

    def _answer(self) -> None:
        while True:
            line = self._lines.readline()
            if line.startswith("OK"):
                return
            if not line or line.startswith("KO"):
                raise testlab.LabError(f"the emulator's console said: {line.strip()}")

    def _send(self, command: str) -> None:
        self._lines.write(command + "\n")
        self._lines.flush()
        self._answer()

    def _at(self, x: int, y: int, down: bool) -> None:
        self._send(f"event mouse {x} {y} 0 {int(down)}")

    def swipe(self, start: int, end: int, y: int = 1300) -> None:
        steps = 8
        self._at(start, y, True)
        for step in range(1, steps + 1):
            time.sleep(0.012)
            self._at(start + (end - start) * step // steps, y, True)
        self._at(end, y, False)

    def double_tap(self, x: int = 540, y: int = 1300) -> None:
        for _ in range(2):
            self._at(x, y, True)
            time.sleep(0.03)
            self._at(x, y, False)
            time.sleep(0.08)


def move(serial: str, gesture: str, times: int = 1) -> None:
    with Finger(serial) as finger:
        for _ in range(times):
            if gesture == "next":
                finger.swipe(250, 850)
            elif gesture == "previous":
                finger.swipe(850, 250)
            else:
                finger.double_tap()
            time.sleep(_REST)


def look(serial: str, picture: Path) -> None:
    result = subprocess.run(
        [
            str(android_emulator.sdk() / "platform-tools" / "adb"),
            *("-s", serial, "exec-out", "screencap", "-p"),
        ],
        capture_output=True,
        timeout=60,
        check=True,
    )
    picture.write_bytes(result.stdout)


def show_what_it_says(serial: str) -> None:
    """Have TalkBack write its speech on the screen. It keeps that for good.

    Only its own pages have the switch, so they are walked, by what they are
    called; TalkBack has to be off, or it takes the taps for itself.
    """
    adb = android_emulator.adb
    adb("shell", "am", "start", "-W", "-n", _SETTINGS, serial=serial)
    try:
        for page in _WAY:
            _press(serial, _found(serial, page))
        row = _found(serial, _CAPTIONS)
        if not _is_on(serial, row):
            _press(serial, row)
            if not _is_on(serial, _found(serial, _CAPTIONS)):
                raise testlab.LabError(f"TalkBack kept {_CAPTIONS!r} off")
    finally:
        adb("shell", "am", "force-stop", PACKAGE, serial=serial)


Box = tuple[int, int, int, int]


def _nodes(serial: str) -> list[tuple[dict[str, str], Box]]:
    adb = android_emulator.adb
    adb("shell", "uiautomator", "dump", "/sdcard/testlab.xml", serial=serial)
    tree = adb("shell", "cat", "/sdcard/testlab.xml", serial=serial)
    adb("shell", "rm", "-f", "/sdcard/testlab.xml", serial=serial)
    return [
        (node.attrib, tuple(map(int, re.findall(r"\d+", node.attrib["bounds"]))))
        for node in ElementTree.fromstring(tree).iter("node")
    ]


def _found(serial: str, text: str) -> Box:
    """Where the line that reads [text] is, going down the page for it."""
    for _ in range(6):
        for node, box in _nodes(serial):
            if node.get("text") == text:
                return box
        android_emulator.adb(
            *("shell", "input", "swipe", "540", "1700", "540", "900", "300"),
            serial=serial,
        )
        time.sleep(0.6)
    raise testlab.LabError(f"TalkBack's settings have no {text!r}")


def _press(serial: str, box: Box) -> None:
    left, top, right, bottom = box
    android_emulator.adb(
        *("shell", "input", "tap", str((left + right) // 2), str((top + bottom) // 2)),
        serial=serial,
    )
    time.sleep(1)


def _is_on(serial: str, row: Box) -> bool:
    """Whether the switch on the line of [row] is on."""
    middle = (row[1] + row[3]) // 2
    return any(
        node.get("checkable") == "true"
        and node.get("checked") == "true"
        and box[1] <= middle <= box[3]
        for node, box in _nodes(serial)
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("gesture", choices=("next", "previous", "press", "look"))
    parser.add_argument("what", nargs="?", help="how many times, or the picture")
    arguments = parser.parse_args()
    try:
        serial = android_emulator.testlab_emulator()
        if arguments.gesture == "look":
            look(serial, Path(arguments.what or "talkback.png"))
        else:
            move(serial, arguments.gesture, int(arguments.what or 1))
        return 0
    except testlab.LabError as error:
        print(f"talkback: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
