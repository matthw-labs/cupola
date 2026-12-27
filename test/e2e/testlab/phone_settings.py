"""How the testlab's phones are set up to be read: large text, bold, contrast,
less motion, and Android's own voice.

~~~bash
python3 test/e2e/testlab/phone_settings.py --on android large-text bold-text
python3 test/e2e/testlab/phone_settings.py --on iphone          # as it comes
~~~

They are the phone's settings and not the app's, so the app is told of them the
way it is told on a phone somebody owns. A phone is set to exactly what is
named, and to how it comes for the rest: whoever takes it next never finds what
the last one needed.

The simulator has no VoiceOver, so `spoken` is Android's alone.
"""

from __future__ import annotations

import argparse
import subprocess
import sys

import android_emulator
import talkback
import testlab

LARGE_TEXT = "large-text"
BOLD_TEXT = "bold-text"
CONTRAST = "contrast"
STILL = "still"
SPOKEN = "spoken"
SETTINGS = (LARGE_TEXT, BOLD_TEXT, CONTRAST, STILL, SPOKEN)

_SERVICE = f"{talkback.PACKAGE}/{talkback.PACKAGE}.TalkBackService"


def put(device: str, wanted: tuple[str, ...] = ()) -> None:
    """Set [device], one of the testlab's phones, to [wanted] and nothing else."""
    for name in wanted:
        if name not in SETTINGS:
            raise testlab.LabError(
                f"no phone setting named {name!r}; there are: {', '.join(SETTINGS)}"
            )
    if android_emulator.is_emulator(device):
        _android(device, wanted)
    else:
        _iphone(device, wanted)


def _android(serial: str, wanted: tuple[str, ...]) -> None:
    def shell(*command: str) -> str:
        return android_emulator.adb("shell", *command, serial=serial)

    # 200% is where Android's own slider ends, and what every screen promises.
    shell("settings", "put", "system", "font_scale", _either(LARGE_TEXT, wanted, "2.0", "1.0"))
    shell("settings", "put", "secure", "font_weight_adjustment", _either(BOLD_TEXT, wanted, "300", "0"))
    shell("settings", "put", "secure", "contrast_level", _either(CONTRAST, wanted, "1.0", "0.0"))
    for scale in ("animator_duration_scale", "transition_animation_scale", "window_animation_scale"):
        shell("settings", "put", "global", scale, _either(STILL, wanted, "0", "1"))
    # Off first: with it on, the taps below would be TalkBack's.
    shell("settings", "delete", "secure", "enabled_accessibility_services")
    shell("settings", "put", "secure", "accessibility_enabled", "0")
    if SPOKEN in wanted:
        # It asks for this on a page of its own the first time, over the app.
        shell("pm", "grant", talkback.PACKAGE, "android.permission.POST_NOTIFICATIONS")
        talkback.show_what_it_says(serial)
        shell("settings", "put", "secure", "enabled_accessibility_services", _SERVICE)
        shell("settings", "put", "secure", "accessibility_enabled", "1")


def _iphone(udid: str, wanted: tuple[str, ...]) -> None:
    if SPOKEN in wanted:
        raise testlab.LabError(
            "the simulator has no VoiceOver: play this one on android"
        )

    def simctl(*command: str) -> None:
        result = subprocess.run(
            ["xcrun", "simctl", *command], text=True, capture_output=True, timeout=60
        )
        if result.returncode != 0:
            raise testlab.LabError(
                f"simctl {command[0]} failed: {result.stderr.strip()[-1000:]}"
            )

    # 194%: the nearest step to the 200% every screen promises. The three after
    # it go to 310%, where nothing is.
    simctl("ui", udid, "content_size", _either(LARGE_TEXT, wanted, "accessibility-large", "large"))
    simctl("ui", udid, "increase_contrast", _either(CONTRAST, wanted, "enabled", "disabled"))
    for key, name in (
        ("EnhancedTextLegibilityEnabled", BOLD_TEXT),
        ("ReduceMotionEnabled", STILL),
    ):
        simctl(
            *("spawn", udid, "defaults", "write", "com.apple.Accessibility"),
            *(key, "-bool", _either(name, wanted, "true", "false")),
        )


def _either(name: str, wanted: tuple[str, ...], on: str, off: str) -> str:
    return on if name in wanted else off


def main() -> int:
    import app_config

    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("settings", nargs="*", metavar="setting", help=", ".join(SETTINGS))
    parser.add_argument(
        "--on", dest="phone", choices=app_config.PHONES, default=app_config.IPHONE
    )
    arguments = parser.parse_args()
    try:
        put(app_config.testlab_phone(arguments.phone), tuple(arguments.settings))
        return 0
    except testlab.LabError as error:
        print(f"phone_settings: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
