#!/usr/bin/env python3
"""Control plane for the disposable Cupola testlab.

The lab is a Compose project on OrbStack. This command is the only supported
way to move it between states: bring profiles up, seed, snapshot, reset,
apply a scenario, inject a fault, and check that the whole thing is healthy.

Two rules shape the code:

* The host owns Docker. Nothing here runs the Docker socket inside a
  container; Dockge talks to its own ``docker:dind`` sidecar.
* State is data, not a rebuild. A snapshot archives the bind-mounted state
  directories while the containers are stopped, and a reset restores them
  byte for byte before starting anything again.

The same commands are exposed on 127.0.0.1 for the journeys, which run inside
the app sandbox and cannot start processes. The token lives in the chmod-600
credentials file and is never printed.
"""

from __future__ import annotations

import argparse
import contextlib
import hmac
import http.server
import importlib
import json
import os
import re
import shutil
import signal
import sqlite3
import stat
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path
from typing import Any, Callable, Iterable

import houses
import lab_place
import lease as leases
import personas
import process_ownership
import remote
import sparse_files

TESTLAB_DIR = Path(__file__).resolve().parent
REPO_ROOT = TESTLAB_DIR.parents[2]

# The other modules of the lab import this one by name. When the CLI runs
# this file as a script, that name would load a second copy of it, with a
# second `LabError` the caller would not catch. One module, one error.
if __name__ == "__main__":
    sys.modules.setdefault("testlab", sys.modules[__name__])

HOUSE = houses.CURRENT
COMPOSE_FILE = REPO_ROOT / HOUSE.compose
LAB_ROOT = HOUSE.root
_state_setting = Path(
    os.environ.get("CUPOLA_TESTLAB_STATE_DIR", LAB_ROOT / "state")
)
if not _state_setting.is_absolute():
    _state_setting = REPO_ROOT / _state_setting
STATE_ROOT = _state_setting.resolve()
SNAPSHOT_ROOT = (LAB_ROOT / "snapshots").resolve()
CREDENTIALS = STATE_ROOT / "credentials.env"
PORTS_FILE = LAB_ROOT / "ports.json"
PROJECT = HOUSE.project
# The volume `docker-dind` keeps its images and containers in, by its name in
# the Compose file.
DOCKGE_DISK = "cupola-dind"
PROFILES = HOUSE.profiles
TOXIPROXY_URL = os.environ.get(
    "CUPOLA_TESTLAB_TOXIPROXY_URL", "http://127.0.0.1:8474"
)

# The app talks to the proxy ports; the direct ports stay for the transport
# harness, which must not depend on the fault layer.
PROXIES: dict[str, tuple[str, int, int]] = {
    "seerr": ("seerr", 5055, 25055),
    "radarr": ("radarr", 7878, 27878),
    "sonarr": ("sonarr", 8989, 28989),
    "lidarr": ("lidarr", 8686, 28686),
    "readarr": ("readarr", 8787, 28787),
    "prowlarr": ("prowlarr", 9696, 29696),
    "bazarr": ("bazarr", 6767, 26767),
    "qbittorrent": ("qbittorrent", 8080, 8080),
    "transmission": ("transmission", 9091, 29091),
    "sabnzbd": ("sabnzbd", 8080, 28082),
    "nzbget": ("nzbget", 6789, 26789),
    "jellyfin": ("jellyfin", 8096, 28096),
    "emby": ("emby", 8096, 28098),
    "tracearr": ("tracearr", 3000, 23000),
    "plex": ("plex", 32400, 23240),
    "dockge": ("dockge", 5001, 25001),
    "npm": ("nginx-proxy-manager", 81, 28181),
    "truenas": ("truenas-mock", 8460, 28460),
    "unraid": ("unraid-mock", 8480, 28480),
}
if HOUSE.small:
    # The fault layer is the big house's: a small one is reached directly.
    PROXIES = {}

FAULT_MODES = ("down", "timeout", "slow", "flap", "clear")


class LabError(RuntimeError):
    pass


def credentials(path: Path | None = None) -> dict[str, str]:
    """The lab's disposable secrets: this machine's, or the file at [path]."""
    path = path or CREDENTIALS
    values: dict[str, str] = {}
    if not path.exists():
        return values
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        values[key] = value
    if HOUSE.small and path == CREDENTIALS:
        # One control plane, the big house's, serves this one in a folder.
        big = credentials(houses.HOUSES[houses.BIG].root / "state" / path.name)
        control = "CUPOLA_TESTLAB_CONTROL"
        if token := big.get(f"{control}_TOKEN"):
            values[f"{control}_TOKEN"] = token
            values[f"{control}_URL"] = (
                f"{big[f'{control}_URL']}/houses/{HOUSE.name}"
            )
    return values


def control_token() -> str:
    return credentials().get("CUPOLA_TESTLAB_CONTROL_TOKEN", "")


def compose_command(
    *args: str, profiles: Iterable[str] = PROFILES
) -> list[str]:
    command = ["docker", "compose", "-p", PROJECT, "-f", str(COMPOSE_FILE)]
    for profile in profiles:
        command.extend(["--profile", profile])
    command.extend(args)
    return command


def run(
    command: list[str],
    *,
    check: bool = True,
    capture: bool = False,
    timeout: float | None = None,
) -> subprocess.CompletedProcess[str]:
    environment = os.environ.copy()
    environment["CUPOLA_TESTLAB_STATE_DIR"] = str(STATE_ROOT)
    result = subprocess.run(
        command,
        cwd=REPO_ROOT,
        env=environment,
        text=True,
        capture_output=capture,
        timeout=timeout,
    )
    if check and result.returncode != 0:
        detail = (result.stderr or result.stdout or "").strip()
        raise LabError(
            f"{' '.join(command[:4])} failed with {result.returncode}: {detail}"
        )
    return result


def ensure_docker() -> None:
    context = run(["docker", "context", "show"], capture=True).stdout.strip()
    if context != lab_place.DOCKER_CONTEXT:
        raise LabError(
            f"the testlab requires the Docker context {lab_place.DOCKER_CONTEXT!r} "
            f"(current: {context!r}). A machine that is only the lab names its "
            "own with CUPOLA_TESTLAB_DOCKER_CONTEXT"
        )


def ensure_state() -> None:
    require_safe_state_root()
    STATE_ROOT.mkdir(parents=True, exist_ok=True)
    LAB_ROOT.mkdir(parents=True, exist_ok=True)


def prepare_bind_mounts() -> None:
    """Make the folders the containers mount, before Docker does.

    A bind mount whose folder is missing is made by the Docker daemon, which on
    Linux means by root: Seerr, which runs as another user, then exits, and the
    arrs cannot write in the media folder. OrbStack hides the ownership, so the
    Mac never saw it.
    """
    result = run(
        compose_command("config", "--format", "json", profiles=("*",)),
        capture=True,
    )
    for service in json.loads(result.stdout)["services"].values():
        for volume in service.get("volumes", []):
            if volume.get("type") != "bind":
                continue
            source = Path(volume["source"])
            if _is_within(source, STATE_ROOT):
                source.mkdir(parents=True, exist_ok=True)


def compose_up(extra_profiles: Iterable[str] = ()) -> None:
    ensure_docker()
    ensure_state()
    prepare_bind_mounts()
    profiles = tuple(dict.fromkeys((*PROFILES, *extra_profiles)))
    command = compose_command("up", "-d", "--wait", profiles=profiles)
    print("[testlab] starting the containers", file=sys.stderr)
    run(command, capture=True, timeout=600)
    if PROXIES:
        ensure_proxies()
        seeder_warm()


def compose_down() -> None:
    ensure_docker()
    print("[testlab] stopping the containers", file=sys.stderr)
    run(compose_command("down", "--remove-orphans"), capture=True, timeout=300)


def ps_records() -> list[dict[str, Any]]:
    result = run(
        compose_command("ps", "--format", "json"),
        capture=True,
        check=False,
    )
    records: list[dict[str, Any]] = []
    for line in result.stdout.splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            records.append(json.loads(line))
        except json.JSONDecodeError:
            continue
    return records


def lab_status() -> dict[str, Any]:
    records = ps_records()
    containers = []
    for record in records:
        containers.append(
            {
                "service": record.get("Service") or record.get("Name"),
                "name": record.get("Name"),
                "state": record.get("State"),
                "health": record.get("Health") or "",
            }
        )
    proxies = []
    if PROXIES:
        with contextlib.suppress(LabError):
            proxies = proxy_records()
    return {
        "house": HOUSE.name,
        "host": HOUSE.app_host,
        "awayHost": HOUSE.app_host if HOUSE.small else lab_place.AWAY_HOST,
        "project": PROJECT,
        "stateRoot": str(STATE_ROOT),
        "containers": sorted(
            containers, key=lambda item: str(item.get("service") or "")
        ),
        "proxies": sorted(
            (proxy.get("name") for proxy in proxies if proxy.get("name"))
        ),
        "snapshots": sorted(
            path.name for path in SNAPSHOT_ROOT.glob("*") if path.is_dir()
        )
        if SNAPSHOT_ROOT.exists()
        else [],
    }


def wait_for_toxiproxy(timeout: float = 30) -> None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            toxiproxy("GET", "/version")
            return
        except LabError:
            time.sleep(0.5)
    raise LabError(f"toxiproxy did not answer at {TOXIPROXY_URL}")


def toxiproxy(
    method: str, path: str, payload: dict[str, Any] | None = None
) -> dict[str, Any]:
    data = None
    headers = {"Accept": "application/json"}
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        headers["Content-Type"] = "application/json"
    request = urllib.request.Request(
        f"{TOXIPROXY_URL}{path}", data=data, method=method, headers=headers
    )
    try:
        with urllib.request.urlopen(request, timeout=8) as response:
            body = response.read()
    except (urllib.error.URLError, TimeoutError) as error:
        raise LabError(f"toxiproxy is not reachable: {error}") from error
    if not body:
        return {}
    try:
        return json.loads(body)
    except json.JSONDecodeError as error:
        raise LabError(f"toxiproxy answered with invalid JSON: {error}") from error


def proxy_records() -> list[dict[str, Any]]:
    """Toxiproxy answers ``/proxies`` with a map keyed by proxy name."""
    body = toxiproxy("GET", "/proxies")
    if isinstance(body, dict):
        if isinstance(body.get("proxies"), list):
            return list(body["proxies"])
        return [value for value in body.values() if isinstance(value, dict)]
    if isinstance(body, list):
        return list(body)
    return []


def away_services() -> list[str]:
    """The services the lab also serves away from home, which are P7's."""
    sys.path.insert(0, str(TESTLAB_DIR))
    import app_config as app_writer

    return sorted(
        {
            instance.service
            for instance in app_writer.instances_for("P7")
            if instance.away
        }
    )


def ensure_proxies() -> None:
    wait_for_toxiproxy()
    existing = {proxy["name"]: proxy for proxy in proxy_records()}
    for name, (upstream, port, listen_port) in PROXIES.items():
        desired_upstream = f"{upstream}:{port}"
        desired_listen = f"0.0.0.0:{listen_port}"
        current = existing.get(name)
        if current is not None:
            if (
                current.get("upstream") == desired_upstream
                and current.get("listen") == desired_listen
            ):
                continue
            toxiproxy("DELETE", f"/proxies/{name}")
        toxiproxy(
            "POST",
            "/proxies",
            {
                "name": name,
                "listen": desired_listen,
                "upstream": desired_upstream,
                "enabled": True,
            },
        )
    if PROXIES:
        services = away_services()
        import faults_lab

        for service in services:
            faults_lab.ensure_away(service)
    PORTS_FILE.write_text(
        json.dumps(
            {name: spec[2] for name, spec in PROXIES.items()},
            indent=2,
            sort_keys=True,
        )
        + "\n",
        encoding="utf-8",
    )


def clear_toxics(name: str) -> None:
    proxy = toxiproxy("GET", f"/proxies/{name}")
    for toxic in proxy.get("toxics", []):
        toxiproxy("DELETE", f"/proxies/{name}/toxics/{toxic['name']}")


def seeder_warm() -> None:
    """Make the local seeder announce to the tracker before it is needed.

    qBittorrent persists the last tracker error in its resume data. A golden
    snapshot can therefore carry a `Host not found` from the first start, when
    the indexer was not up yet, and wait out its retry interval while a
    download sits at zero. Reannouncing after the indexer is healthy clears it;
    if it does not, one restart of the seeder does.
    """
    import http.cookiejar
    import urllib.parse

    env = credentials()
    user = env.get("CUPOLA_TESTLAB_QBITTORRENT_USERNAME", "admin")
    password = env.get("CUPOLA_TESTLAB_QBITTORRENT_PASSWORD", "")
    if not password:
        return

    def announce() -> bool:
        jar = http.cookiejar.CookieJar()
        opener = urllib.request.build_opener(
            urllib.request.HTTPCookieProcessor(jar)
        )
        try:
            form = urllib.parse.urlencode(
                {"username": user, "password": password}
            ).encode()
            login = urllib.request.Request(
                "http://127.0.0.1:8081/api/v2/auth/login",
                data=form,
                headers={
                    "Content-Type": "application/x-www-form-urlencoded"
                },
            )
            opener.open(login, timeout=5).read()
            info = json.load(
                opener.open(
                    "http://127.0.0.1:8081/api/v2/torrents/info", timeout=5
                )
            )
            hashes = "|".join(
                str(item.get("hash")) for item in info if item.get("hash")
            )
            if not hashes:
                return True
            reannounce = urllib.request.Request(
                "http://127.0.0.1:8081/api/v2/torrents/reannounce",
                data=urllib.parse.urlencode({"hashes": hashes}).encode(),
                headers={
                    "Content-Type": "application/x-www-form-urlencoded"
                },
            )
            opener.open(reannounce, timeout=5).read()
            time.sleep(2)
            for item in info:
                hash_value = item.get("hash")
                if not hash_value:
                    continue
                trackers = json.load(
                    opener.open(
                        "http://127.0.0.1:8081/api/v2/torrents/trackers"
                        f"?hash={hash_value}",
                        timeout=5,
                    )
                )
                for tracker in trackers:
                    if "testlab-indexer" in str(tracker.get("url")):
                        if tracker.get("status") != 2:
                            return False
            return True
        except (OSError, ValueError):
            return False

    if announce():
        return
    run(
        compose_command("restart", "qbittorrent-seed"),
        capture=True,
        timeout=60,
    )
    time.sleep(3)
    announce()


def fault(service: str, mode: str, milliseconds: int | None = None) -> dict[str, Any]:
    if not PROXIES:
        raise LabError(f"the {HOUSE.name} house has no fault layer")
    if service not in PROXIES:
        raise LabError(
            f"unknown service {service!r}; choose one of "
            + ", ".join(sorted(PROXIES))
        )
    if mode not in FAULT_MODES:
        raise LabError(f"unknown fault {mode!r}; choose one of {FAULT_MODES}")
    wait_for_toxiproxy()
    if mode == "down":
        # A disabled Toxiproxy listener still accepts the TCP connection and
        # closes it before the headers, which reads as an unreadable answer.
        # A reset is what a dead host looks like at the socket, and it is the
        # state the app paints red.
        toxiproxy("POST", f"/proxies/{service}", {"enabled": True})
        clear_toxics(service)
        toxiproxy(
            "POST",
            f"/proxies/{service}/toxics",
            {
                "name": "testlab-down",
                "type": "reset_peer",
                "stream": "downstream",
                "toxicity": 1.0,
                "attributes": {"timeout": 0},
            },
        )
        return {"service": service, "fault": "down"}
    if mode == "clear":
        toxiproxy("POST", f"/proxies/{service}", {"enabled": True})
        clear_toxics(service)
        return {"service": service, "fault": "clear"}
    if mode == "slow":
        delay = milliseconds if milliseconds and milliseconds > 0 else 1500
        clear_toxics(service)
        toxiproxy(
            "POST",
            f"/proxies/{service}/toxics",
            {
                "name": "testlab-latency",
                "type": "latency",
                "stream": "downstream",
                "toxicity": 1.0,
                "attributes": {"latency": delay},
            },
        )
        return {"service": service, "fault": "slow", "milliseconds": delay}
    if mode == "timeout":
        clear_toxics(service)
        toxiproxy(
            "POST",
            f"/proxies/{service}/toxics",
            {
                "name": "testlab-timeout",
                "type": "timeout",
                "stream": "downstream",
                "toxicity": 1.0,
                "attributes": {"timeout": 0},
            },
        )
        return {"service": service, "fault": "timeout"}
    # A flap is not a background daemon: half the connections time out, which
    # is what an intermittent link reads like at the socket, and it is
    # repeatable without a process this command would have to keep alive.
    clear_toxics(service)
    toxiproxy(
        "POST",
        f"/proxies/{service}/toxics",
        {
            "name": "testlab-flap",
            "type": "timeout",
            "stream": "downstream",
            "toxicity": 0.5,
            "attributes": {"timeout": 0},
        },
    )
    return {"service": service, "fault": "flap"}


def hash_tree(root: Path, *, ignore: Iterable[str] = ("dind",)) -> dict[str, str]:
    ignored = set(ignore)
    digests: dict[str, str] = {}
    if not root.exists():
        return digests
    for path in sorted(root.rglob("*")):
        relative = path.relative_to(root)
        if relative.parts and relative.parts[0] in ignored:
            continue
        if not path.is_file():
            continue
        digests[str(relative)] = sparse_files.digest(path)
    return digests


_SNAPSHOT_NAME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]*")


def _is_within(path: Path, root: Path) -> bool:
    try:
        path.relative_to(root)
        return True
    except ValueError:
        return False


def _overlaps(a: Path, b: Path) -> bool:
    return a == b or _is_within(a, b) or _is_within(b, a)


def require_safe_state_root() -> None:
    """Refuse a state root outside the lab's own directory or over a snapshot.

    ``CUPOLA_TESTLAB_STATE_DIR`` is read before anything runs. A path that
    resolves outside ``.ai/testlab``, or that is (or contains) the
    snapshot root, could make a reset delete work that is not the lab's.
    """
    if not _is_within(STATE_ROOT, LAB_ROOT) or STATE_ROOT == LAB_ROOT:
        raise LabError(
            f"refusing state directory outside {LAB_ROOT}: {STATE_ROOT}"
        )
    if _overlaps(STATE_ROOT, SNAPSHOT_ROOT):
        raise LabError(
            "refusing a state directory that overlaps the snapshots: "
            f"{STATE_ROOT} and {SNAPSHOT_ROOT}"
        )


def _snapshot_name(name: str) -> str:
    if not name or not _SNAPSHOT_NAME.fullmatch(name):
        raise LabError(
            "a snapshot needs a simple name: letters, digits, dot, dash or "
            "underscore, beginning with a letter or digit"
        )
    return name


def require_safe_tree(root: Path, *, label: str) -> None:
    """Refuse a tree whose links point outside itself.

    A snapshot is copied back into the lab's state, so a link to ``/`` or to
    the repository would turn a restore into a write outside the sandbox.
    Broken links are refused too: they cannot be verified, and a later write
    through one would land wherever the missing target would have been.
    """
    if not root.exists():
        return
    for directory, names, _ in os.walk(root, followlinks=False):
        for name in names:
            path = Path(directory) / name
            if not path.is_symlink():
                continue
            relative = path.relative_to(root)
            if relative.parts and relative.parts[0] == "dind":
                continue
            target = path.resolve()
            if not target.exists():
                raise LabError(f"{label} has a broken link: {relative}")
            if not _is_within(target, root.resolve()):
                raise LabError(
                    f"{label} has a link outside itself: {relative} -> {target}"
                )


def snapshot_path(name: str) -> Path:
    """The one directory a snapshot name may name, proved before any write."""
    _snapshot_name(name)
    target = SNAPSHOT_ROOT / name
    if target.is_symlink():
        raise LabError(f"snapshot {name!r} is a symbolic link")
    if target.parent.resolve() != SNAPSHOT_ROOT:
        raise LabError(f"snapshot {name!r} escapes {SNAPSHOT_ROOT}")
    return target


def reset_source(name: str) -> Path:
    """The snapshot a reset may read, proved before services stop."""
    source = snapshot_path(name)
    if not source.is_dir():
        raise LabError(f"snapshot {name!r} does not exist")
    resolved = source.resolve()
    if resolved.parent != SNAPSHOT_ROOT:
        raise LabError(f"snapshot {name!r} escapes {SNAPSHOT_ROOT}")
    if _overlaps(resolved, STATE_ROOT):
        raise LabError(
            f"snapshot {name!r} overlaps the state directory; reset would "
            "destroy its own source"
        )
    require_safe_tree(resolved, label=f"snapshot {name!r}")
    return resolved


def _not_copied(*names: str) -> Callable[[str, list[str]], set[str]]:
    """What a copy of the state leaves out: these names, sockets and pipes.

    A service killed before it could tidy up leaves its socket behind
    (qBittorrent's `ipc-socket`). It holds nothing, nothing can copy it, and one
    of them was enough to refuse a whole reset. The service makes its own again.
    """
    named = shutil.ignore_patterns(*names)

    def leave_out(directory: str, entries: list[str]) -> set[str]:
        left = set(named(directory, entries))
        for entry in entries:
            mode = os.lstat(os.path.join(directory, entry)).st_mode
            if stat.S_ISSOCK(mode) or stat.S_ISFIFO(mode):
                left.add(entry)
        return left

    return leave_out


def copy_tree(
    source: Path, destination: Path, *, keep_dind: bool = False, merge: bool = False
) -> None:
    if destination.exists() and not merge:
        shutil.rmtree(destination)
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copytree(
        source,
        destination,
        ignore=_not_copied() if keep_dind else _not_copied("dind"),
        symlinks=True,
        copy_function=sparse_files.copy,
        dirs_exist_ok=merge,
    )


def copy_state(destination: Path) -> None:
    copy_tree(STATE_ROOT, destination)


def wipe_state_except_dind() -> None:
    for child in STATE_ROOT.iterdir():
        if child.name == "dind":
            continue
        if child.is_dir() and not child.is_symlink():
            shutil.rmtree(child)
        else:
            child.unlink()


def verify_restored(snapshot: Path) -> None:
    expected = hash_tree(snapshot)
    actual = hash_tree(STATE_ROOT)
    if expected != actual:
        missing = sorted(set(expected) - set(actual))
        extra = sorted(set(actual) - set(expected))
        changed = sorted(
            key
            for key in set(expected) & set(actual)
            if expected[key] != actual[key]
        )
        raise LabError(
            "restored state differs from the snapshot: "
            f"missing={missing[:3]} extra={extra[:3]} changed={changed[:3]}"
        )


def snapshot(name: str, force: bool = False) -> dict[str, Any]:
    require_safe_state_root()
    require_safe_tree(STATE_ROOT, label="the state directory")
    target = snapshot_path(name)
    if target.exists() and not force:
        raise LabError(f"snapshot {name!r} exists; pass --force to replace it")
    compose_down()
    try:
        copy_state(target)
    except Exception:
        # The snapshot could not be made; leave the lab running rather than
        # down with no snapshot to show for it.
        compose_up()
        raise
    compose_up()
    return {
        "snapshot": name,
        "files": len(hash_tree(target)),
        "stateRoot": str(STATE_ROOT),
    }


#: The services that keep their library in step with a catalogue on the internet.
CATALOGUED = ("radarr", "sonarr", "lidarr", "readarr")


def still_catalogues() -> None:
    """Keep the arrs from asking their catalogues the moment they start.

    Each of them refreshes its whole library once a day, so a snapshot older than
    that sent all four to the internet at every reset, in the first minute of
    every run, for answers the snapshot does not hold. As far as they know they
    have just done it, for good. A refresh that is asked for by name still runs.
    """
    for service in CATALOGUED:
        for path in STATE_ROOT.glob(f"*/{service}.db"):
            with contextlib.closing(sqlite3.connect(path)) as library, library:
                library.execute(
                    "UPDATE ScheduledTasks SET LastExecution = "
                    "'2099-01-01 00:00:00Z' WHERE TypeName LIKE '%.Refresh%' "
                    "AND TypeName NOT LIKE '%.RefreshMonitoredDownloads%'"
                )


def empty_dockge_disk() -> None:
    """Throw away the disk of Dockge's own Docker, once the containers are down.

    No snapshot holds it, so a restored state and an old disk disagree: a run cut
    off halfway left containers whose stack file was gone, Dockge went on listing
    their stack, and the `dockge-lab` scenario refused a name it did not make.
    The snapshot has no container there, so an empty disk is what goes with it.
    """
    volumes = run(
        [
            "docker",
            "volume",
            "ls",
            "--quiet",
            "--filter",
            f"label=com.docker.compose.project={PROJECT}",
            "--filter",
            f"label=com.docker.compose.volume={DOCKGE_DISK}",
        ],
        capture=True,
    ).stdout.split()
    if volumes:
        run(["docker", "volume", "rm", *volumes], capture=True, timeout=120)


def reset(name: str = "golden", *, leave_down: bool = False) -> dict[str, Any]:
    """Replace the state with a snapshot, or leave the old state intact.

    The snapshot is staged and verified before services stop. The current
    state is copied to a backup before its first file is removed. A failed
    copy or a verification mismatch restores the backup, so a reset can fail
    without destroying the lab.
    """
    require_safe_state_root()
    source = reset_source(name)
    require_safe_tree(STATE_ROOT, label="the state directory")
    STATE_ROOT.mkdir(parents=True, exist_ok=True)
    token = uuid.uuid4().hex
    staging = LAB_ROOT / f".restore-{token}"
    backup = LAB_ROOT / f".restore-backup-{token}"

    # Stage first: a broken snapshot fails with the old state untouched and
    # the containers still up.
    try:
        copy_tree(source, staging)
        if hash_tree(source) != hash_tree(staging):
            raise LabError(f"snapshot {name!r} could not be staged faithfully")
    except Exception:
        shutil.rmtree(staging, ignore_errors=True)
        raise

    compose_down()
    try:
        try:
            copy_state(backup)
        except Exception:
            # The backup failed before a single file was removed.
            shutil.rmtree(staging, ignore_errors=True)
            shutil.rmtree(backup, ignore_errors=True)
            compose_up()
            raise

        try:
            wipe_state_except_dind()
            copy_tree(staging, STATE_ROOT, keep_dind=True, merge=True)
            verify_restored(source)
            # A snapshot carries the world it was taken with. The world is the
            # code's (world.dart), so the copy is re-exported from this
            # checkout: a stale one would seed the wrong library.
            try:
                if not HOUSE.small:
                    export_world()
            except LabError as error:
                raise LabError(
                    f"snapshot {name!r} restored, but its world could not be "
                    f"exported from this checkout, so the reset is undone: {error}"
                ) from error
        except Exception as error:
            # Put the lab back the way it was before trying the snapshot.
            try:
                wipe_state_except_dind()
                copy_tree(backup, STATE_ROOT, keep_dind=True, merge=True)
            except Exception as restore_error:
                raise LabError(
                    "the snapshot failed and the previous state could not be "
                    f"restored; its copy is at {backup}: {restore_error}"
                ) from error
            shutil.rmtree(staging, ignore_errors=True)
            shutil.rmtree(backup, ignore_errors=True)
            compose_up()
            raise
    finally:
        # On success these are no longer needed. On a failed restore the
        # backup is kept above and this removes only the staging directory.
        shutil.rmtree(staging, ignore_errors=True)

    shutil.rmtree(backup, ignore_errors=True)
    try:
        still_catalogues()
        empty_dockge_disk()
    finally:
        if not leave_down:
            # Toxiproxy comes back with its own original config, which predates
            # the proxies this checkout names; starting the lab puts them back.
            compose_up()
    return {
        "snapshot": name,
        "files": len(hash_tree(source)),
        "stateRoot": str(STATE_ROOT),
    }


def play(arguments: argparse.Namespace) -> dict[str, Any]:
    """Start a playback on the lab, and pause or stop it on request.

    Jellyfin and Emby are the real ones: the helper opens a session with a
    dedicated device, then the helper's own pause/stop reports move it. Plex is
    the spike: its session comes from a part read, and the app's Stop is behind
    Plex Pass, so only the helper's stop and a declared refusal exist.
    """

    env = dict(os.environ)
    env.setdefault("CUPOLA_TESTLAB_STATE_DIR", str(STATE_ROOT))
    env.setdefault(
        "CUPOLA_TESTLAB_CREDENTIALS_FILE", str(STATE_ROOT / "credentials.env")
    )
    if arguments.server in ("jellyfin", "emby"):
        device = arguments.device or "cupola-play"
        script = TESTLAB_DIR / f"{arguments.server}_play.py"
        common = [
            sys.executable,
            str(script),
            "--device",
            device,
            "--user",
            arguments.user,
        ]
        subprocess.run(
            [*common, "--title", arguments.title],
            check=True,
            env=env,
        )
        if arguments.pause:
            subprocess.run([*common, "--pause"], check=True, env=env)
        if arguments.stop:
            subprocess.run([*common, "--stop"], check=True, env=env)
        return {
            "server": arguments.server,
            "title": arguments.title,
            "device": device,
            "paused": arguments.pause,
            "stopped": arguments.stop,
        }

    if arguments.pause:
        raise LabError(
            "Plex has no pause this app can reach; only the helper's stop exists"
        )
    script = TESTLAB_DIR / "plex_play.py"
    base = [sys.executable, str(script), "--state-dir", str(STATE_ROOT)]
    subprocess.run([*base, "play"], check=True, env=env)
    if arguments.stop:
        subprocess.run([*base, "stop"], check=True, env=env)
    return {
        "server": "plex",
        "title": arguments.title,
        "stopped": arguments.stop,
    }


def scenario_module(name: str) -> Any:
    module_name = name.replace("-", "_")
    if not module_name.replace("_", "").isalnum():
        raise LabError("scenario needs a simple module name")
    sys.path.insert(0, str(TESTLAB_DIR))
    return importlib.import_module(f"scenarios.{module_name}")


def scenario_apply(name: str) -> dict[str, Any]:
    module = scenario_module(name)
    instance = module.SCENARIO
    compose_up(getattr(instance, "profiles", ()))
    instance.apply()
    instance.verify()
    return {"scenario": name, "applied": True}


def scenario_teardown(name: str) -> dict[str, Any]:
    module = scenario_module(name)
    instance = module.SCENARIO
    instance.teardown()
    instance.verify_absent()
    return {"scenario": name, "tornDown": True}


def scenario_list() -> dict[str, Any]:
    directory = TESTLAB_DIR / "scenarios"
    names = sorted(
        path.stem
        for path in directory.glob("*.py")
        if path.stem not in ("__init__", "base")
    )
    return {"scenarios": names}


def export_world() -> dict[str, Any]:
    ensure_state()
    if lab_place.WORLD_FILE:
        source = Path(lab_place.WORLD_FILE)
        if not source.is_file():
            raise LabError(f"CUPOLA_TESTLAB_WORLD names no file: {source}")
        shutil.copyfile(source, STATE_ROOT / "world.json")
        return {"world": str(STATE_ROOT / "world.json")}
    result = run(
        [
            "dart",
            "run",
            "tool/testlab/export_world.dart",
            "--output",
            str(STATE_ROOT / "world.json"),
        ],
        capture=True,
        timeout=300,
    )
    if result.stdout:
        sys.stderr.write(result.stdout)
    return {"world": str(STATE_ROOT / "world.json")}


def forge() -> dict[str, Any]:
    ensure_docker()
    ensure_state()
    run(
        compose_command(
            "run",
            "--rm",
            "--build",
            "testlab-forge",
            profiles=(*PROFILES, "forge"),
        ),
        capture=True,
        timeout=600,
    )
    return {"forged": True}


def build_house() -> dict[str, Any]:
    """A small house from nothing to its snapshot, left down like any other.

    Always from nothing: what makes a small house is the first start of its
    services, and that happens once.
    """
    if not HOUSE.small:
        raise LabError("the big house is built by bootstrap.sh")
    require_safe_state_root()
    compose_down()
    if STATE_ROOT.exists():
        shutil.rmtree(STATE_ROOT)
    for name, tracked in HOUSE.finds.items():
        copy = STATE_ROOT / name
        copy.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(REPO_ROOT / tracked, copy)
    # A simulator among its services is built from this code: `up` alone keeps
    # the image it finds.
    run(compose_command("build", "-q"), capture=True, timeout=600)
    compose_up()
    run([sys.executable, str(TESTLAB_DIR / HOUSE.seed)], timeout=600)
    report = doctor()
    if not report["ok"]:
        return report
    snapshot(SHARED_SNAPSHOT, force=True)
    compose_down()
    return report


def put_back() -> dict[str, Any]:
    """What happens between two leases: every change undone, then the snapshot.

    A small house is left down: it is up only while somebody has it.
    """
    process_ownership.stop_all()
    return reset(SHARED_SNAPSHOT, leave_down=HOUSE.small)


def seed() -> dict[str, Any]:
    if HOUSE.small:
        raise LabError(
            f"the {HOUSE.name} house is built, not seeded: it is what its "
            "services make at their first start"
        )
    ensure_state()
    export_world()
    forge()
    result = run(
        [
            sys.executable,
            str(TESTLAB_DIR / "seed_lab.py"),
            "--state-dir",
            str(STATE_ROOT),
        ],
        capture=True,
        timeout=600,
    )
    if result.stdout:
        sys.stderr.write(result.stdout)
    return {"seeded": True, "stateRoot": str(STATE_ROOT)}


def spike() -> dict[str, Any]:
    forge()
    from spike_media import run as run_spike

    return run_spike()


def doctor() -> dict[str, Any]:
    checks: list[dict[str, Any]] = []
    require_safe_state_root()

    def check(name: str, ok: bool, detail: str = "") -> None:
        checks.append({"check": name, "ok": ok, "detail": detail})

    try:
        context = run(["docker", "context", "show"], capture=True).stdout.strip()
        check(
            f"docker context is {lab_place.DOCKER_CONTEXT}",
            context == lab_place.DOCKER_CONTEXT,
            context,
        )
    except LabError as error:
        check(
            f"docker context is {lab_place.DOCKER_CONTEXT}", False, str(error)
        )
    check("compose file exists", COMPOSE_FILE.is_file(), str(COMPOSE_FILE))
    check("state root exists", STATE_ROOT.is_dir(), str(STATE_ROOT))
    if CREDENTIALS.exists():
        mode = CREDENTIALS.stat().st_mode & 0o777
        check("credentials are chmod 600", mode == 0o600, oct(mode))
        check("control token exists", bool(control_token()))
    else:
        check("credentials are chmod 600", False, "credentials.env is missing")
        check("control token exists", False, "credentials.env is missing")
    records = ps_records()
    unhealthy = [
        record
        for record in records
        if (record.get("Health") or "").lower() not in ("", "healthy")
        or (record.get("State") or "").lower() != "running"
    ]
    check(
        "every container is running and healthy",
        bool(records) and not unhealthy,
        f"{len(records)} containers, {len(unhealthy)} not healthy",
    )
    if HOUSE.small:
        check(f"the house is what it says: {HOUSE.title}", *_read_back([HOUSE.seed, "--check"]))
    else:
        _check_the_big_house(check)
    return {"ok": all(item["ok"] for item in checks), "checks": checks}


def _check_the_big_house(check: Callable[..., None]) -> None:
    """The fault layer, the addresses away and the seeded worlds."""
    try:
        proxies = proxy_records()
        missing = sorted(set(PROXIES) - {proxy["name"] for proxy in proxies})
        check("every proxy exists", not missing, ",".join(missing))
    except LabError as error:
        check("every proxy exists", False, str(error))
    try:
        sys.path.insert(0, str(TESTLAB_DIR))
        import faults_lab

        # P7 reaches these away from home. A listener that exists is not
        # enough: the host must reach each published port, or the profile
        # carries an address no app can use.
        services = away_services()
        unreachable = []
        for service in services:
            answered, _ = faults_lab.probe_proxy(
                service, port=faults_lab.away_port(service)
            )
            if not answered:
                unreachable.append(service)
        check(
            "every away address answers from the host",
            not unreachable,
            ",".join(unreachable) if unreachable else f"{len(services)} services",
        )
    except (LabError, OSError) as error:
        check("every away address answers from the host", False, str(error))
    try:
        with urllib.request.urlopen(
            "http://127.0.0.1:8188/healthz", timeout=3
        ) as answer:
            check("the indexer answers", answer.status == 200)
    except (urllib.error.URLError, TimeoutError) as error:
        check("the indexer answers", False, str(error))
    world = STATE_ROOT / "world.json"
    if world.is_file():
        try:
            document = json.loads(world.read_text(encoding="utf-8"))
            titles = document.get("titles")
            check(
                "the world is exported",
                isinstance(titles, list) and len(titles) > 0,
                f"{len(titles) if isinstance(titles, list) else 0} titles",
            )
        except (OSError, ValueError) as error:
            check("the world is exported", False, str(error))
    else:
        check("the world is exported", False, str(world))
    report = STATE_ROOT / "seed-report.json"
    if report.is_file():
        try:
            left = json.loads(report.read_text(encoding="utf-8"))["warnings"]
            check(
                "the seed left nothing undone",
                not left,
                f"{len(left)} parts: {left[0][:160]}" if left else "",
            )
        except (OSError, ValueError, KeyError) as error:
            check("the seed left nothing undone", False, str(error))
    else:
        check("the seed left nothing undone", False, "no seed-report.json")
    for name, script in WORLDS.items():
        check(name, *_read_back(script))


#: The worlds the seed builds, each with the script that can read it back.
#: Containers that answer prove a lab that is up, not one that is seeded: the
#: seed carries on past a part it could not make, so the doctor looks.
WORLDS = {
    "the libraries hold their files": ["library_files.py", "--check"],
    "the Seerr world is whole": ["seerr_world.py", "--check"],
    "Jellyfin holds its libraries": ["jellyfin_media.py", "--verify"],
    "Emby holds its libraries": ["emby_media.py", "--verify"],
    "Tracearr watches both": ["tracearr_lab.py", "--verify"],
}


def _read_back(script: list[str]) -> tuple[bool, str]:
    try:
        result = run(
            [sys.executable, str(TESTLAB_DIR / script[0]), *script[1:]],
            check=False,
            capture=True,
            timeout=120,
        )
    except subprocess.TimeoutExpired:
        return False, "no answer in 120s"
    if result.returncode == 0:
        return True, ""
    lines = [line for line in (result.stderr or result.stdout).splitlines() if line]
    return False, lines[-1][:200] if lines else f"exit {result.returncode}"


def app_config(
    profile: str, apply_to: str | None = None, udid: str | None = None
) -> dict[str, Any]:
    """Write the app's configuration for [profile] and answer what it holds.

    The file is the app's own storage, key for key: the addresses and the
    names in `SharedPreferences`, the keys and the sessions in the secure
    storage. It lives in the lab's state with mode 600, beside the other
    disposable secrets, and never in the repository.

    The app reads it through the app-side writer, which hands the two maps
    to the app's own stores: the secure storage is the app's own keychain
    and nothing outside the app can write it. With [apply_to], the writer is
    run on that target, which reads the file itself.
    """
    import app_config as writer
    from scenarios.app_config import bring_up

    chosen = writer.require_profile(profile)
    # First what the profile talks to: the edge's certificate is one of the
    # things written down.
    bring_up(chosen)
    target = writer.write(chosen)
    report = writer.summary(chosen)
    report["file"] = str(target)
    report["mode"] = "0600"
    if apply_to:
        report["applied"] = writer.apply_to_target(apply_to, chosen, udid)
    return report


def restart(service: str) -> dict[str, Any]:
    """Restart one container, for a setting its service reads only at start."""
    if not re.fullmatch(r"[a-z0-9-]+", service):
        raise LabError(f"no container is called {service!r}")
    run(compose_command("restart", service), capture=True, timeout=300)
    run(
        compose_command("up", "-d", "--no-deps", "--wait", service),
        capture=True,
        timeout=300,
    )
    return {"restarted": service}


def rotate(origin: str) -> dict[str, Any]:
    """New certificates on an origin of the lab, and their fingerprints."""
    import caddy_lab
    import edge_lab

    origins = {"edge": edge_lab, "caddy": caddy_lab}
    if origin not in origins:
        raise LabError("usage: rotate " + "|".join(origins))
    answer = origins[origin].rotate()
    return answer if isinstance(answer, dict) else {"fingerprint": answer}


def app_config_document(house: houses.House, profile: str) -> dict[str, Any]:
    """The configuration of [profile] in [house], as it was written.

    What the app reads: the addresses and the names in `SharedPreferences`,
    the keys and the sessions in the secure storage, with the keys
    `SettingsService` writes. Served over the control API for an app the
    sandbox keeps out of the lab's state directory.
    """
    chosen = profile.strip().upper()
    if not re.fullmatch(r"[A-Z0-9]+", chosen):
        raise LabError(f"unknown profile {profile!r}")
    target = house.root / "state" / "app" / f"{chosen}.json"
    if house.name == HOUSE.name:
        target = STATE_ROOT / "app" / f"{chosen}.json"
    if not target.is_file():
        raise LabError(f"{chosen} has no configuration yet: {target}")
    return json.loads(target.read_text(encoding="utf-8"))


def dispatch_in(
    house: str, command: str, arguments: list[str]
) -> dict[str, Any]:
    """`dispatch`, in the house [house].

    A process works on one house, so another one's command is a process of its
    own: `testlab.py dispatch`, which answers on its last line.
    """
    if house == HOUSE.name:
        return dispatch(command, arguments)
    result = subprocess.run(
        [sys.executable, str(Path(__file__)), "dispatch", command, *arguments],
        cwd=REPO_ROOT,
        env=houses.environment(house),
        text=True,
        capture_output=True,
    )
    sys.stderr.write(result.stderr)
    if result.returncode != 0:
        lines = [line for line in result.stderr.splitlines() if line.strip()]
        reason = lines[-1] if lines else f"exit {result.returncode}"
        raise LabError(reason.removeprefix("testlab: "))
    return json.loads(result.stdout.splitlines()[-1])


#: What only the control plane asks for, never a caller of its API.
INTERNAL = frozenset({"put-back"})


def dispatch(command: str, arguments: list[str]) -> dict[str, Any]:
    """Run one whitelisted command for the local control API."""
    if command == "put-back":
        return put_back()
    if command == "status":
        return lab_status()
    if command == "up":
        compose_up(arguments)
        return {"up": True, "host": HOUSE.app_host, "profiles": list(arguments)}
    if command == "down":
        compose_down()
        return {"down": True}
    if command == "seed":
        return seed()
    if command == "snapshot":
        if not arguments:
            raise LabError("snapshot needs a name")
        return snapshot(arguments[0], force="--force" in arguments)
    if command == "reset":
        return reset(arguments[0] if arguments else "golden")
    if command == "scenario":
        if not arguments:
            raise LabError("scenario needs list, apply or teardown")
        action = arguments[0]
        if action == "list":
            return scenario_list()
        if action in ("apply", "teardown") and len(arguments) > 1:
            if action == "apply":
                return scenario_apply(arguments[1])
            return scenario_teardown(arguments[1])
        raise LabError("usage: scenario list|apply <name>|teardown <name>")
    if command == "fault":
        if len(arguments) < 2:
            raise LabError("usage: fault <service> down|timeout|slow <ms>|flap|clear")
        milliseconds = None
        if len(arguments) > 2:
            try:
                milliseconds = int(arguments[2])
            except ValueError as error:
                raise LabError("slow needs milliseconds") from error
        return fault(arguments[0], arguments[1], milliseconds)
    if command == "doctor":
        return doctor()
    if command == "app-config":
        if not arguments:
            raise LabError("usage: app-config <profile>")
        return app_config(arguments[0])
    if command in ("restart", "rotate"):
        if len(arguments) != 1:
            raise LabError(f"usage: {command} <name>")
        return restart(arguments[0]) if command == "restart" else rotate(arguments[0])
    if command == "spike":
        return spike()
    if command == "proxies":
        ensure_proxies()
        return {"proxies": list(PROXIES), "portsFile": str(PORTS_FILE)}
    raise LabError(f"command {command!r} is not available over the control API")


#: What changes the lab, and so asks a shared one for its lease. `scenario
#: list` is the one reading among them (see `_changes_the_lab`).
CHANGES = frozenset(
    {
        "up",
        "down",
        "seed",
        "snapshot",
        "reset",
        "scenario",
        "fault",
        "app-config",
        "restart",
        "rotate",
        "spike",
        "proxies",
    }
)


#: The snapshot a shared lab returns to between two leases.
SHARED_SNAPSHOT = "golden"


def _changes_the_lab(command: str, arguments: list[str]) -> bool:
    return command in CHANGES and [command, *arguments[:1]] != [
        "scenario",
        "list",
    ]


def _refuse_a_second_small_house(house: houses.House) -> None:
    """The small houses share one address, so one is lent at a time.

    A lease is the promise that the house can be opened: without this, the
    second holder learnt it from Docker, as a network that overlaps another.
    """
    if not house.small:
        return
    for name, book in ControlHandler.books.items():
        if name == house.name or not houses.HOUSES[name].small:
            continue
        held = book.status()
        if held["state"] == "taken":
            raise leases.LeaseError(
                f"{held['holder']} has the {name} house for {held['minutesLeft']} "
                "more minutes, and one small house is up at a time"
            )
        if held["state"] == "cleaning":
            raise leases.LeaseError(
                f"the {name} house is being put back, and one small house is up "
                "at a time: try again shortly"
            )


def lease_command(
    house: houses.House,
    book: leases.LeaseBook,
    arguments: list[str],
    presented: str,
) -> dict[str, Any]:
    """`lease status|take <who> [minutes] [why]|extend <minutes>|release`."""
    action = arguments[0] if arguments else "status"
    try:
        if action == "status":
            return book.status()
        if action == "take" and len(arguments) > 1:
            _refuse_a_second_small_house(house)
            minutes = (
                int(arguments[2])
                if len(arguments) > 2
                else leases.DEFAULT_MINUTES
            )
            return book.take(arguments[1], minutes, " ".join(arguments[3:]))
        if action == "extend" and len(arguments) == 2:
            return book.extend(presented, int(arguments[1]))
        if action == "release":
            return book.release(presented)
    except ValueError as error:
        raise LabError("a lease is measured in whole minutes") from error
    raise LabError(
        "usage: lease status|take <who> [minutes] [why]|extend <minutes>|release"
    )


class ControlHandler(http.server.BaseHTTPRequestHandler):
    server_version = "CupolaTestlab/1.0"

    #: The leases of a shared lab, by house. A lab on somebody's own Mac has
    #: none: there is nobody to take it from.
    books: dict[str, leases.LeaseBook] = {}

    #: One change at a time in each house: two resets at once would each wipe
    #: the other's work halfway through.
    changing = {name: threading.Lock() for name in houses.HOUSES}

    #: One lease command at a time: two small houses asked for together would
    #: each see the other free.
    lending = threading.Lock()

    def log_message(self, format: str, *args: Any) -> None:
        # The request path is safe; query strings never carry the token.
        sys.stderr.write("[testlab] %s\n" % (format % args))

    def _route(self) -> tuple[houses.House | None, str]:
        """The house the path names, and what it asks of it.

        A small house is a folder of the API: `/houses/first-day/command` is to
        it what `/command` is to the big one, so a caller given that base
        address needs to know nothing else.
        """
        match = re.fullmatch(r"/houses/([a-z0-9-]+)(/.*)", self.path)
        if match is None:
            return HOUSE, self.path
        return houses.HOUSES.get(match[1]), match[2]

    def _authorised(self) -> bool:
        expected = control_token()
        if not expected:
            self._answer(503, {"error": "the control token is missing"})
            return False
        header = self.headers.get("Authorization", "")
        presented = header.removeprefix("Bearer ").strip()
        if not hmac.compare_digest(presented, expected):
            self._answer(401, {"error": "unauthorised"})
            return False
        return True

    def _answer(self, status: int, payload: dict[str, Any]) -> None:
        self._send(
            status, json.dumps(payload).encode("utf-8"), "application/json"
        )

    def _send(self, status: int, body: bytes, content_type: str) -> None:
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:  # noqa: N802 - the HTTP verb is the name
        if self.path == "/health":
            self._answer(200, {"ok": True})
            return
        house, path = self._route()
        if house is None:
            self._answer(404, {"error": "no such house"})
            return
        if path == "/status":
            if self._authorised():
                try:
                    self._answer(200, dispatch_in(house.name, "status", []))
                except LabError as error:
                    self._answer(400, {"error": str(error)})
            return
        if path.startswith("/app-config"):
            # The configuration of a profile, for the app that has to read it:
            # a sandboxed app cannot reach the lab's state directory, and the
            # keys are in there. The token is the same one every other command
            # asks for, and the file never leaves the state directory.
            if not self._authorised():
                return
            query = urllib.parse.parse_qs(urllib.parse.urlparse(path).query)
            profile = (query.get("profile") or [""])[0].strip().upper()
            if not profile:
                self._answer(400, {"error": "the profile is missing"})
                return
            try:
                self._answer(200, app_config_document(house, profile))
            except LabError as error:
                self._answer(404, {"error": str(error)})
            return
        if path.startswith("/state?"):
            # The few files a run on another machine reads. The names are a
            # closed list, so no path ever comes from the caller.
            if not self._authorised():
                return
            query = urllib.parse.parse_qs(urllib.parse.urlparse(path).query)
            name = (query.get("name") or [""])[0]
            state = STATE_ROOT if house is HOUSE else house.root / "state"
            source = state / name
            if name not in remote.STATE_FILES or not source.is_file():
                self._answer(404, {"error": "no such file"})
                return
            self._send(200, source.read_bytes(), "application/octet-stream")
            return
        self._answer(404, {"error": "not found"})

    def do_POST(self) -> None:  # noqa: N802 - the HTTP verb is the name
        house, path = self._route()
        if house is None or path != "/command":
            self._answer(404, {"error": "not found"})
            return
        if not self._authorised():
            return
        length = int(self.headers.get("Content-Length", "0"))
        if length <= 0 or length > 65536:
            self._answer(400, {"error": "a small JSON body is required"})
            return
        try:
            body = json.loads(self.rfile.read(length))
            command = str(body["command"])
            arguments = [str(item) for item in body.get("arguments", [])]
            # No secret is ever an argument, and "POST /command" names nothing.
            where = f"[{house.name}] " if house.small else ""
            self.log_message("%s%s", where, " ".join([command, *arguments])[:200])
        except (KeyError, TypeError, ValueError, json.JSONDecodeError):
            self._answer(400, {"error": "expected {command, arguments}"})
            return
        presented = self.headers.get(remote.LEASE_HEADER, "").strip()
        book = self.books.get(house.name)
        changing = self.changing[house.name]
        try:
            if command in INTERNAL:
                raise LabError(f"command {command!r} is the lab's own")
            if self.books and book is None:
                raise LabError(
                    f"the {house.name} house was never built on this lab: "
                    f"lab.sh build --house {house.name}"
                )
            if command == "lease":
                if book is None:
                    raise LabError("this lab is not shared: it has no lease")
                with self.lending:
                    answer = lease_command(house, book, arguments, presented)
                self._answer(200, answer)
                return
            if not _changes_the_lab(command, arguments):
                self._answer(200, dispatch_in(house.name, command, arguments))
                return
            if book is not None:
                book.require(presented)
                if command == "snapshot" and arguments[:1] == [SHARED_SNAPSHOT]:
                    raise LabError(
                        f"{SHARED_SNAPSHOT!r} is what every lease goes back to: "
                        "it is made on the lab's own machine. Pick another name"
                    )
            if not changing.acquire(blocking=False):
                raise leases.LeaseError(
                    "the lab is still on the last command: try again shortly"
                )
            try:
                self._answer(200, dispatch_in(house.name, command, arguments))
            finally:
                changing.release()
        except leases.LeaseError as error:
            self._answer(409, {"error": str(error)})
        except LabError as error:
            self._answer(400, {"error": str(error)})
        except Exception as error:  # noqa: BLE001 - answer, never drop the socket
            # A scenario that raises its own error used to close the connection
            # with no answer, which reached the app as "connection closed before
            # full header was received" and named nothing. The control plane
            # now says what happened.
            self._answer(500, {"error": f"{type(error).__name__}: {error}"})


def _putting_back(house: houses.House) -> Callable[[], None]:
    def clean() -> None:
        with ControlHandler.changing[house.name]:
            dispatch_in(house.name, "put-back", [])

    return clean


def serve(port: int, shared: bool = False) -> None:
    if HOUSE.small:
        raise LabError("one control plane serves every house: start the big one's")
    token = control_token()
    if not token:
        raise LabError(
            "the control token is missing; run test/e2e/testlab/bootstrap.sh"
        )
    if lab_place.BIND != lab_place.LOOPBACK and not shared:
        raise LabError(
            "a control plane that listens beyond this machine is a shared lab: "
            "pass --shared, or leave CUPOLA_TESTLAB_BIND alone"
        )
    server = http.server.ThreadingHTTPServer(
        (lab_place.BIND, port), ControlHandler
    )
    server.daemon_threads = True
    if shared:
        reset_source(SHARED_SNAPSHOT)

        def keep(book: leases.LeaseBook) -> None:
            while True:
                book.tick()
                time.sleep(5)

        for house in houses.HOUSES.values():
            if not (house.root / "snapshots" / SHARED_SNAPSHOT).is_dir():
                continue
            book = leases.LeaseBook(house.root / "lease.json", _putting_back(house))
            ControlHandler.books[house.name] = book
            # A thread each: one house put back never keeps another waiting.
            threading.Thread(target=keep, args=(book,), daemon=True).start()
    print(
        f"[testlab] control API on http://{lab_place.APP_HOST}:{port}"
        f"{', shared by lease' if shared else ''}",
        flush=True,
    )
    # Asked to stop, it answers nobody new and finishes the change it is on: a
    # reset cut in half leaves containers half restored.
    signal.signal(
        signal.SIGTERM,
        lambda *_: threading.Thread(target=server.shutdown).start(),
    )
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        for changing in ControlHandler.changing.values():
            changing.acquire()


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Control plane for the disposable Cupola testlab."
    )
    commands = parser.add_subparsers(dest="command", required=True)

    up = commands.add_parser("up", help="start the lab and its proxies")
    up.add_argument("--profile", action="append", default=[])

    commands.add_parser("down", help="stop the lab, keeping its state")
    commands.add_parser(
        "prepare", help="make the folders the containers mount, and nothing else"
    )
    commands.add_parser("status", help="print containers and proxies")
    commands.add_parser("houses", help="the houses of the lab, and who lives there")
    persona_parser = commands.add_parser(
        "persona", help="who the lab is for: their card, and the way into their house"
    )
    persona_parser.add_argument("action", choices=("list", "enter", "verify"))
    persona_parser.add_argument("name", nargs="?", default="")
    persona_parser.add_argument("--udid", default=None)
    commands.add_parser(
        "build-house", help="make a small house from nothing, and its snapshot"
    )
    inner = commands.add_parser("dispatch", help=argparse.SUPPRESS)
    inner.add_argument("rest", nargs=argparse.REMAINDER)
    commands.add_parser("seed", help="run the deterministic seed")
    commands.add_parser("doctor", help="check the lab end to end")
    commands.add_parser("proxies", help="create or repair the toxiproxy proxies")
    commands.add_parser("spike", help="parse the forge's files through the arrs")

    restart_parser = commands.add_parser("restart", help="restart one container")
    restart_parser.add_argument("name")
    rotate_parser = commands.add_parser(
        "rotate", help="make new certificates on an origin of the lab"
    )
    rotate_parser.add_argument("name", choices=("edge", "caddy"))

    snapshot_parser = commands.add_parser("snapshot", help="archive the state")
    snapshot_parser.add_argument("name")
    snapshot_parser.add_argument("--force", action="store_true")

    reset_parser = commands.add_parser("reset", help="restore a snapshot")
    reset_parser.add_argument("name", nargs="?", default="golden")

    scenario = commands.add_parser("scenario", help="apply a scenario")
    scenario.add_argument("action", choices=("list", "apply", "teardown"))
    scenario.add_argument("name", nargs="?")

    fault_parser = commands.add_parser("fault", help="inject a service fault")
    fault_parser.add_argument("service")
    fault_parser.add_argument("mode", choices=FAULT_MODES)
    fault_parser.add_argument("milliseconds", nargs="?", type=int)

    serve_parser = commands.add_parser("serve", help="run the local control API")
    serve_parser.add_argument("--port", type=int, default=8799)
    serve_parser.add_argument(
        "--shared",
        action="store_true",
        help="ask for a lease before any change, and put the lab back after it",
    )

    connect_parser = commands.add_parser(
        "connect", help="use a lab on another machine from this one"
    )
    connect_parser.add_argument("url", help="its control API, http://<host>:8799")
    connect_parser.add_argument(
        "--token-file",
        default="-",
        help="a file with the control token; standard input by default",
    )
    commands.add_parser("disconnect", help="forget the lab on another machine")
    commands.add_parser(
        "sync", help="bring the lab's credentials and worlds to this machine"
    )

    lease_parser = commands.add_parser(
        "lease", help="take, keep or give back a shared lab"
    )
    lease_parser.add_argument(
        "action", choices=("status", "take", "extend", "release")
    )
    lease_parser.add_argument("who", nargs="?", default="")
    lease_parser.add_argument(
        "--minutes", type=int, default=leases.DEFAULT_MINUTES
    )
    lease_parser.add_argument("--why", default="")
    lease_parser.add_argument(
        "--wait",
        type=int,
        default=0,
        metavar="SECONDS",
        help="how long to wait for the lab to be free",
    )

    app_config_parser = commands.add_parser(
        "app-config", help="write the app's configuration for a profile"
    )
    app_config_parser.add_argument(
        "profile",
        help="the profile to configure the app for: P1 to P10, or NEW for an app "
        "nobody has opened yet"
    )
    app_config_parser.add_argument(
        "--apply",
        choices=("macos", "ios-simulator", "android-emulator"),
        default=None,
        help="configure the app on that target, which reads the file itself",
    )
    app_config_parser.add_argument(
        "--udid", default=None, help="the simulator's udid, for --apply"
    )
    play_parser = commands.add_parser(
        "play", help="start, pause or stop a playback session"
    )
    play_parser.add_argument("title")
    play_parser.add_argument(
        "--server", choices=("jellyfin", "emby", "plex"), default="jellyfin"
    )
    play_parser.add_argument(
        "--user", choices=("admin", "viewer"), default="viewer"
    )
    play_parser.add_argument("--device")
    play_parser.add_argument("--pause", action="store_true")
    play_parser.add_argument("--stop", action="store_true")
    journeys_parser = commands.add_parser(
        "journeys", help="run the UI journeys on one of the testlab's phones"
    )
    journeys_parser.add_argument(
        "names",
        nargs="*",
        help="which ones, by file: seerr_requests, unraid... All by default",
    )
    journeys_parser.add_argument(
        "--plain-name", default="", help="only the tests with this in the name"
    )
    journeys_parser.add_argument("--udid", default=None)
    journeys_parser.add_argument(
        "--on",
        dest="phone",
        choices=("iphone", "android"),
        default="iphone",
        help="which of the testlab's phones: its simulator, or its emulator",
    )
    journeys_parser.add_argument(
        "--set",
        dest="settings",
        action="append",
        choices=("large-text", "bold-text", "contrast", "still"),
        default=[],
        help="a setting the phone has for the run; repeat it for more",
    )
    e2e_parser = commands.add_parser(
        "e2e", help="run the e2e tests that need no screen, against the lab"
    )
    e2e_parser.add_argument(
        "names",
        nargs="*",
        help="which ones, by file: transport, faults... All by default",
    )
    parser.add_argument(
        "--house",
        choices=tuple(houses.HOUSES),
        default=houses.CURRENT.name,
        help="which house of the lab, before the command: the big one by default",
    )
    parser.add_argument(
        "--local",
        action="store_true",
        help="this machine's own lab, even when connected to another",
    )
    return parser.parse_args(argv)


def print_checks(report: dict[str, Any]) -> int:
    for item in report["checks"]:
        mark = "ok" if item["ok"] else "FAIL"
        print(f"[{mark}] {item['check']} {item['detail']}".rstrip())
    return 0 if report["ok"] else 1


def connect(url: str, token_file: str) -> dict[str, Any]:
    text = (
        sys.stdin.read()
        if token_file == "-"
        else Path(token_file).read_text(encoding="utf-8")
    ).strip()
    if not text:
        raise LabError("the control token is empty")
    lab = remote.Remote(url, text)
    status = lab.command("lease", ["status"], timeout=15)
    lab.save()
    return {"connected": lab.url, "files": lab.sync(), "lease": status}


def lease_from_here(lab: remote.Remote, arguments: argparse.Namespace) -> Any:
    if arguments.action == "take":
        if not arguments.who:
            raise LabError("say who takes it: testlab.py lease take <who>")
        return lab.take(
            arguments.who, arguments.minutes, arguments.why, wait=arguments.wait
        )
    if arguments.action == "release":
        return lab.release()
    if arguments.action == "extend":
        return lab.command("lease", ["extend", str(arguments.minutes)])
    return lab.command("lease", ["status"])


def forwarded(arguments: argparse.Namespace) -> list[str]:
    """The arguments of a command, as the control API spells them."""
    command = arguments.command
    if command == "up":
        return list(arguments.profile)
    if command == "snapshot":
        return [arguments.name, *(["--force"] if arguments.force else [])]
    if command in ("reset", "restart", "rotate"):
        return [arguments.name]
    if command == "scenario":
        return [arguments.action, *([arguments.name] if arguments.name else [])]
    if command == "fault":
        milliseconds = arguments.milliseconds
        return [
            arguments.service,
            arguments.mode,
            *([str(milliseconds)] if milliseconds is not None else []),
        ]
    return []


def main_elsewhere(lab: remote.Remote, arguments: argparse.Namespace) -> int:
    """The same commands, for a lab that runs on another machine."""
    command = arguments.command
    if command in remote.FORWARDED:
        answer = lab.command(command, forwarded(arguments))
        if command == "doctor":
            return print_checks(answer)
        if command == "scenario" and arguments.action != "list":
            lab.refresh(remote.SCENARIO_FILES)
    elif command == "lease":
        answer = lease_from_here(lab, arguments)
    elif command == "sync":
        answer = {"files": lab.sync(), "folder": str(lab.state_dir)}
    elif command == "app-config":
        answer = app_config_elsewhere(lab, arguments)
    elif command == "persona":
        return enter_as(personas.load(arguments.name), lab, arguments.udid)
    elif command == "journeys":
        import journeys

        return journeys.run(arguments, lab)
    elif command == "e2e":
        import journeys

        return journeys.run_e2e(arguments, lab)
    else:
        raise LabError(
            f"{command} runs on the lab's own machine ({lab.url}); --local "
            "means this machine's lab"
        )
    print(json.dumps(answer, indent=2))
    return 0


def show_persona(arguments: argparse.Namespace) -> int:
    if arguments.action == "list" or not arguments.name:
        for name in personas.names():
            persona = personas.load(name)
            print(f"{name:<15} {persona.title} ({persona.house}, {persona.profile})")
        return 0
    print(personas.load(arguments.name).verified_by)
    return 0


def enter_as(
    persona: personas.Persona, lab: remote.Remote | None, udid: str | None
) -> int:
    """Take the persona's house, start their day, and set their app up."""
    import journeys

    if lab is None:
        compose_up()
        send = dispatch
    else:
        lab.sync()
        if not journeys.still_held(lab):
            lab.take(persona.name, leases.DEFAULT_MINUTES, persona.wants, wait=300)
        send = lab.command
    for command in persona.before:
        send(command[0], list(command[1:]))
    target = "android-emulator" if persona.phone == "android" else "ios-simulator"
    if lab is None:
        app_config(persona.profile, target, udid)
    else:
        app_config_elsewhere(
            lab,
            argparse.Namespace(
                profile=persona.profile, apply=target, udid=udid
            ),
        )
    import app_config as writer
    import phone_settings

    phone_settings.put(writer.testlab_phone(persona.phone, udid))
    phone_settings.put(writer.open_app(persona.phone, udid), persona.settings)
    place = journeys.place(lab)
    print(persona.card(place.host, credentials(place.state_dir / "credentials.env")))
    if lab is not None:
        left = lab.command("lease", ["status"])["minutesLeft"]
        print(
            f"\nThe house is yours for {left} minutes. On the way out: "
            f"testlab.py --house {persona.house} lease release"
        )
    return 0


def app_config_elsewhere(
    lab: remote.Remote, arguments: argparse.Namespace
) -> dict[str, Any]:
    import app_config as writer

    profile = writer.require_profile(arguments.profile)
    document = lab.app_config(profile)
    remote.write_private(
        lab.state_dir / "app" / f"{profile}.json", json.dumps(document, indent=2)
    )
    report: dict[str, Any] = {"profile": profile, "lab": lab.url}
    if arguments.apply:
        lab.sync()
        report["applied"] = writer.apply_to_target(
            arguments.apply,
            profile,
            arguments.udid,
            document=document,
            state_dir=lab.state_dir,
        )
    return report


def main(argv: list[str] | None = None) -> int:
    words = list(argv or sys.argv[1:])
    arguments = parse_args(words)
    if arguments.command == "persona" and arguments.name:
        arguments.house = personas.load(arguments.name).house
    if arguments.house != HOUSE.name:
        # Every module reads which house it works on as it loads: start again.
        os.execve(
            sys.executable,
            [sys.executable, str(Path(__file__)), *words],
            houses.environment(arguments.house),
        )
    try:
        if arguments.command == "houses":
            for house in houses.HOUSES.values():
                lives = ", ".join(house.app_profiles)
                print(f"{house.name:<10} {house.title} ({lives})")
            return 0
        if arguments.command == "persona" and arguments.action != "enter":
            return show_persona(arguments)
        if arguments.command == "dispatch":
            # What a module prints on the way goes to the log: the answer is
            # the one line on standard output.
            with contextlib.redirect_stdout(sys.stderr):
                answer = dispatch(arguments.rest[0], arguments.rest[1:])
            print(json.dumps(answer))
            return 0
        if arguments.command == "connect":
            print(
                json.dumps(
                    connect(arguments.url, arguments.token_file), indent=2
                )
            )
            return 0
        if arguments.command == "disconnect":
            print(json.dumps({"forgotten": remote.Remote.forget()}))
            return 0
        lab = None if arguments.local else remote.Remote.load()
        if lab is not None and arguments.command != "serve":
            return main_elsewhere(lab, arguments)
        if arguments.command in ("lease", "sync"):
            raise LabError("no lab to talk to: testlab.py connect <url> first")
        require_safe_state_root()
        if arguments.command == "up":
            compose_up(arguments.profile)
            print(json.dumps(lab_status(), indent=2))
        elif arguments.command == "down":
            compose_down()
            print(json.dumps({"down": True}))
        elif arguments.command == "prepare":
            ensure_docker()
            ensure_state()
            prepare_bind_mounts()
        elif arguments.command == "status":
            print(json.dumps(lab_status(), indent=2))
        elif arguments.command == "build-house":
            return print_checks(build_house())
        elif arguments.command == "seed":
            print(json.dumps(seed(), indent=2))
        elif arguments.command == "doctor":
            return print_checks(doctor())
        elif arguments.command == "proxies":
            ensure_proxies()
            print(json.dumps({"proxies": list(PROXIES)}, indent=2))
        elif arguments.command == "spike":
            report = spike()
            for item in report["checks"]:
                mark = "ok" if item["ok"] else "FAIL"
                print(f"[{mark}] {item['check']} {item['detail']}".rstrip())
            print(json.dumps(report, indent=2))
            return 0 if report["ok"] else 1
        elif arguments.command == "snapshot":
            print(json.dumps(snapshot(arguments.name, arguments.force), indent=2))
        elif arguments.command == "reset":
            print(json.dumps(reset(arguments.name), indent=2))
        elif arguments.command == "restart":
            print(json.dumps(restart(arguments.name), indent=2))
        elif arguments.command == "rotate":
            print(json.dumps(rotate(arguments.name), indent=2))
        elif arguments.command == "scenario":
            if arguments.action == "list":
                print(json.dumps(scenario_list(), indent=2))
            elif not arguments.name:
                raise LabError("scenario needs a name")
            elif arguments.action == "apply":
                print(json.dumps(scenario_apply(arguments.name), indent=2))
            else:
                print(json.dumps(scenario_teardown(arguments.name), indent=2))
        elif arguments.command == "fault":
            print(
                json.dumps(
                    fault(
                        arguments.service,
                        arguments.mode,
                        arguments.milliseconds,
                    ),
                    indent=2,
                )
            )
        elif arguments.command == "serve":
            serve(arguments.port, arguments.shared)
        elif arguments.command == "app-config":
            print(
                json.dumps(
                    app_config(
                        arguments.profile, arguments.apply, arguments.udid
                    ),
                    indent=2,
                )
            )
        elif arguments.command == "persona":
            return enter_as(personas.load(arguments.name), None, arguments.udid)
        elif arguments.command == "play":
            print(json.dumps(play(arguments), indent=2))
        elif arguments.command == "journeys":
            import journeys

            return journeys.run(arguments, None)
        elif arguments.command == "e2e":
            import journeys

            return journeys.run_e2e(arguments, None)
    except (LabError, remote.RemoteError, leases.LeaseError) as error:
        print(f"testlab: {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
