"""Runs the lab's tests against the lab in use: the UI journeys on the testlab's
simulator or Android emulator, and the e2e tests that need no screen.

~~~bash
python3 test/e2e/testlab/testlab.py journeys                 # all of them
python3 test/e2e/testlab/testlab.py journeys seerr_requests unraid
python3 test/e2e/testlab/testlab.py journeys unraid --plain-name I-18
python3 test/e2e/testlab/testlab.py journeys unraid --on android
python3 test/e2e/testlab/testlab.py e2e transport faults     # testlab_*_e2e_test
~~~

One way to start them, because there are four things to get right each time and
none of them fails loudly when it is wrong: the app must be built as the testlab
(never as the house's app), on the testlab's own phone, with the lab's address
and with the lab's own credentials.

A shared lab is taken for the run when this checkout does not already hold it,
and given back after. The two journeys that need a playback opened beside the
app, S-03 and S-09, are `journey_sessions.py`'s.
"""

from __future__ import annotations

import argparse
import contextlib
import getpass
import os
import subprocess
from dataclasses import dataclass
from pathlib import Path

import android_emulator
import app_config
import houses
import phone_settings
import lab_place
import remote
import testlab

FOLDER = testlab.REPO_ROOT / "integration_test" / "journeys"
SUFFIX = "_journey_test.dart"
LEASE_MINUTES = 90

#: The servers a test plays on, by their direct port.
PLAYED = {"JELLYFIN": 8096, "EMBY": 8097, "PLEX": 32400, "TRACEARR": 3010}


@dataclass(frozen=True)
class Place:
    """The lab a run talks to: where it answers, at home and away from it, and
    where its secrets are."""

    host: str
    away_host: str
    state_dir: Path


def place(lab: remote.Remote | None) -> Place:
    if lab is None:
        host = houses.CURRENT.app_host
        away = host if houses.CURRENT.small else lab_place.AWAY_HOST
        return Place(host, away, testlab.STATE_ROOT)
    return Place(lab.host, lab.away_host, lab.state_dir)


def names() -> list[str]:
    """The journeys of this house: the big one has those no other claims."""
    if houses.CURRENT.small:
        return list(houses.CURRENT.journeys)
    elsewhere = {name for house in houses.HOUSES.values() for name in house.journeys}
    return sorted(
        {path.name.removesuffix(SUFFIX) for path in FOLDER.glob(f"*{SUFFIX}")}
        - elsewhere
    )


def e2e_names() -> list[str]:
    """The e2e tests of this house, shared out as the journeys are."""
    if houses.CURRENT.small:
        if not houses.CURRENT.e2e:
            raise testlab.LabError(
                f"the {houses.CURRENT.name} house has no e2e test of its own"
            )
        return list(houses.CURRENT.e2e)
    elsewhere = {name for house in houses.HOUSES.values() for name in house.e2e}
    folder = testlab.REPO_ROOT / "test" / "e2e"
    return sorted(
        {
            path.name.removeprefix("testlab_").removesuffix("_e2e_test.dart")
            for path in folder.glob("testlab_*_e2e_test.dart")
        }
        - elsewhere
    )


def flutter_test(
    files: list[Path],
    device: str,
    where: Place,
    plain_name: str = "",
    *,
    played: bool = False,
) -> int:
    """`flutter test` on [files], built as the testlab's app.

    [played] says that the caller holds the playbacks S-03 and S-09 read.
    """
    if android_emulator.is_emulator(device):
        if where.host in ("localhost", lab_place.LOOPBACK):
            raise testlab.LabError(
                "an emulator has a loopback of its own: the lab has to be on "
                "the server (testlab.py connect)"
            )
        with android_emulator.holding(where.state_dir, device) as state:
            try:
                return _flutter_test(
                    files, device, where, state, plain_name, played
                )
            finally:
                android_emulator.uninstall(app_config.BUNDLE_ID, device)
    return _flutter_test(
        files, device, where, str(where.state_dir), plain_name, played
    )


def _flutter_test(
    files: list[Path],
    device: str,
    where: Place,
    state: str,
    plain_name: str,
    played: bool,
) -> int:
    environment = {
        **os.environ,
        **app_config.identity_environment("Runner/RunnerTestlab.entitlements"),
    }
    service, group = (
        app_config.TESTLAB_KEYCHAIN_SERVICE,
        app_config.TESTLAB_KEYCHAIN_GROUP,
    )
    command = [
        app_config.TESTLAB_FLUTTER,
        "test",
        *map(str, files),
        "-d",
        device,
        "--tags",
        "e2e",
        "--run-skipped",
        f"--dart-define=CUPOLA_TESTLAB_HOST={where.host}",
        f"--dart-define=CUPOLA_TESTLAB_AWAY_HOST={where.away_host}",
        f"--dart-define=CUPOLA_TESTLAB_STATE_DIR={state}",
        f"--dart-define=CUPOLA_TESTLAB_LEASE={remote.held_lease()}",
        f"--dart-define=CUPOLA_TESTLAB_KEYCHAIN_SERVICE={service}",
        f"--dart-define=CUPOLA_TESTLAB_KEYCHAIN_GROUP={group}",
        # On Android Flutter would take away the package the project names,
        # which is the real app's: the testlab's goes at the end of the run.
        *(["--no-uninstall"] if android_emulator.is_emulator(device) else []),
        *(["--dart-define=CUPOLA_TESTLAB_PLAYED=true"] if played else []),
        *(["--plain-name", plain_name] if plain_name else []),
    ]
    with app_config.keeping_generated_files(), app_config.keeping_no_build():
        return subprocess.run(
            command, cwd=testlab.REPO_ROOT, env=environment
        ).returncode


def _holder() -> str:
    branch = subprocess.run(
        ["git", "branch", "--show-current"],
        cwd=testlab.REPO_ROOT,
        text=True,
        capture_output=True,
        timeout=30,
    ).stdout.strip()
    return branch or getpass.getuser()


def still_held(lab: remote.Remote) -> bool:
    """Whether this checkout's lease still stands, kept long enough for a run.

    The file can outlive the lease it names: one that ran out, or a run that
    was stopped before it could give it back.
    """
    if not remote.held_lease():
        return False
    try:
        lab.command("lease", ["extend", str(LEASE_MINUTES)], timeout=30)
    except remote.RemoteError:
        return False
    return True


@contextlib.contextmanager
def _holding(lab: remote.Remote | None, why: str):
    """The lab for the length of a run, given back only when taken here."""
    if lab is None:
        yield
        return
    lab.sync()
    taken = not still_held(lab)
    if taken:
        lab.take(_holder(), LEASE_MINUTES, why, wait=300)
    try:
        yield
    finally:
        if taken:
            lab.release()


def _chosen(wanted: list[str], known: list[str], what: str) -> list[str]:
    unknown = sorted(set(wanted) - set(known))
    if unknown:
        raise testlab.LabError(
            f"no {what} named {', '.join(unknown)} in the {houses.CURRENT.name} "
            f"house; there are: {', '.join(known)}"
        )
    return wanted or known


def run_e2e(arguments: argparse.Namespace, lab: remote.Remote | None) -> int:
    folder = testlab.REPO_ROOT / "test" / "e2e"
    chosen = _chosen(arguments.names, e2e_names(), "e2e test")
    where = place(lab)
    with _holding(lab, "e2e"):
        # These run on this machine, so they read the environment.
        environment = {
            **os.environ,
            "CUPOLA_TESTLAB_STATE_DIR": str(where.state_dir),
            "CUPOLA_TESTLAB_CREDENTIALS_FILE": str(
                where.state_dir / "credentials.env"
            ),
            "CUPOLA_TESTLAB_SEERR_SARA_FILE": str(
                where.state_dir / "seerr-sara.json"
            ),
            "CUPOLA_TESTLAB_LEASE": remote.held_lease(),
            # The players the tests start run here and talk to the lab.
            **{
                f"CUPOLA_TESTLAB_{name}_URL": f"http://{where.host}:{port}"
                for name, port in PLAYED.items()
            },
        }
        command = [
            app_config.TESTLAB_FLUTTER,
            "test",
            *(str(folder / f"testlab_{name}_e2e_test.dart") for name in chosen),
            "--tags",
            "e2e",
            "--run-skipped",
            # One file at a time: they share one lab.
            "--concurrency=1",
            f"--dart-define=CUPOLA_TESTLAB_HOST={where.host}",
            f"--dart-define=CUPOLA_TESTLAB_AWAY_HOST={where.away_host}",
        ]
        return subprocess.run(
            command, cwd=testlab.REPO_ROOT, env=environment
        ).returncode


def run(arguments: argparse.Namespace, lab: remote.Remote | None) -> int:
    chosen = _chosen(arguments.names, names(), "journey")
    device = app_config.testlab_phone(arguments.phone, arguments.udid)
    phone_settings.put(device, tuple(arguments.settings))
    try:
        with _holding(lab, "journeys"):
            return flutter_test(
                [FOLDER / f"{name}{SUFFIX}" for name in chosen],
                device,
                place(lab),
                arguments.plain_name,
            )
    finally:
        phone_settings.put(device)
