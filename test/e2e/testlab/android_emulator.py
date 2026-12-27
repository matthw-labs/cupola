"""The testlab's Android phone: an emulator, found by the name of its device.

~~~bash
python3 test/e2e/testlab/android_emulator.py          # start it, and wait for it
python3 test/e2e/testlab/android_emulator.py --make   # the first time
python3 test/e2e/testlab/android_emulator.py --stop
~~~

It is 360 points wide, as many Android phones are, and so narrower than the
simulator: a line that fits there may not fit here.

Two things set it apart from the iOS simulator. It has a disk of its own, so the
files a run reads are copied there for its length and taken away after. And its
loopback is its own, so it needs a lab that has an address: the one on the
server, not this Mac's.
"""

from __future__ import annotations

import argparse
import contextlib
import os
import re
import subprocess
import sys
import time
from pathlib import Path
from typing import Iterator

import testlab

#: The emulator the testlab may use. No other is ever written to: a phone
#: somebody owns has no such name, and neither have the other emulators here.
AVD = "Cupola_Testlab"
IMAGE = "system-images;android-36.1;google_apis_playstore;arm64-v8a"

#: Where a run's files go. Any app of the emulator can read them there, which
#: is why the emulator is nobody's but the lab's.
STATE = "/data/local/tmp/cupola-testlab"

#: What `avdmanager` does not ask: a phone 360 points wide, on a small disk.
SHAPE = {
    "hw.lcd.width": "1080",
    "hw.lcd.height": "2340",
    "hw.lcd.density": "480",
    "hw.gpu.enabled": "yes",
    "hw.gpu.mode": "host",
    "hw.keyboard": "yes",
    "disk.dataPartition.size": "4G",
}


def sdk() -> Path:
    named = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
    return Path(named) if named else Path.home() / "Library/Android/sdk"


def adb(*arguments: str, serial: str = "", timeout: float = 120) -> str:
    result = subprocess.run(
        [
            str(sdk() / "platform-tools" / "adb"),
            *(["-s", serial] if serial else []),
            *arguments,
        ],
        text=True,
        capture_output=True,
        timeout=timeout,
    )
    if result.returncode != 0:
        raise testlab.LabError(
            f"adb {arguments[0]} failed: "
            + (result.stderr or result.stdout).strip()[-1000:]
        )
    return result.stdout


def is_emulator(device: str) -> bool:
    """Whether [device] is an Android one, by the serial adb gives emulators."""
    return re.fullmatch(r"emulator-\d+", device) is not None


def _running() -> dict[str, str]:
    """The emulators that are on, each with its name. A phone is never listed."""
    serials = [
        line.split("\t")[0]
        for line in adb("devices").splitlines()
        if line.endswith("\tdevice") and is_emulator(line.split("\t")[0])
    ]
    return {
        serial: adb("emu", "avd", "name", serial=serial).splitlines()[0].strip()
        for serial in serials
    }


def testlab_emulator() -> str:
    """The serial of the testlab's emulator, or a refusal."""
    for serial, name in _running().items():
        if name == AVD:
            return serial
    raise testlab.LabError(
        f"the emulator {AVD!r} is not on. Start it: python3 "
        "test/e2e/testlab/android_emulator.py"
    )


@contextlib.contextmanager
def holding(state: Path, serial: str) -> Iterator[str]:
    """[state] on the emulator for the length of a run, and where it is."""
    adb("shell", "rm", "-rf", STATE, serial=serial)
    try:
        adb("push", f"{state}/.", STATE, serial=serial)
        # They arrive as they left, readable by their owner, and there that is
        # adb and not the app.
        adb("shell", "chmod", "-R", "a+rX", STATE, serial=serial)
        yield STATE
    finally:
        adb("shell", "rm", "-rf", STATE, serial=serial)


def uninstall(package: str, serial: str) -> None:
    """Take [package] off the emulator. One that never got there is fine."""
    if f"package:{package}\n" in adb("shell", "pm", "list", "packages", serial=serial):
        adb("uninstall", package, serial=serial)


def data_folder(serial: str, package: str) -> str:
    """The app's own folder, asked of the app: only a debug build answers."""
    return adb("shell", "run-as", package, "pwd", serial=serial).strip()


def make() -> None:
    folder = Path.home() / ".android" / "avd" / f"{AVD}.avd"
    if folder.exists():
        raise testlab.LabError(f"{folder} is already there")
    if not (sdk() / IMAGE.replace(";", "/")).is_dir():
        raise testlab.LabError(
            f"the image {IMAGE!r} is missing: install it with sdkmanager"
        )
    subprocess.run(
        [
            str(sdk() / "cmdline-tools/latest/bin/avdmanager"),
            *("create", "avd", "-n", AVD, "-k", IMAGE, "-d", "medium_phone"),
        ],
        input="no\n",
        text=True,
        check=True,
    )
    config = folder / "config.ini"
    lines = [
        line
        for line in config.read_text(encoding="utf-8").splitlines()
        if line.split("=")[0].strip() not in SHAPE
    ]
    lines += [f"{key}={value}" for key, value in SHAPE.items()]
    config.write_text("\n".join(lines) + "\n", encoding="utf-8")


def start(window: bool = False, seconds: float = 180) -> str:
    if AVD not in _running().values():
        subprocess.Popen(
            [
                str(sdk() / "emulator" / "emulator"),
                *("-avd", AVD, "-no-audio", "-no-boot-anim", "-no-snapshot"),
                *([] if window else ["-no-window"]),
            ],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        with contextlib.suppress(testlab.LabError):
            serial = testlab_emulator()
            booted = adb("shell", "getprop", "sys.boot_completed", serial=serial)
            if booted.strip() == "1":
                return serial
        time.sleep(2)
    raise testlab.LabError(f"{AVD} did not start in {seconds:.0f} seconds")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--make", action="store_true", help="make it first")
    parser.add_argument("--window", action="store_true", help="show its screen")
    parser.add_argument("--stop", action="store_true", help="turn it off")
    arguments = parser.parse_args()
    try:
        if arguments.stop:
            adb("emu", "kill", serial=testlab_emulator())
            return 0
        if arguments.make:
            make()
        print(start(arguments.window))
        return 0
    except testlab.LabError as error:
        print(f"android_emulator: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
