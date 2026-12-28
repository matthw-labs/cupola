"""The lab on another machine, used from this one with the same commands.

`testlab.py connect` writes down where the lab is. From then on the commands
that change it travel to its control plane instead of reaching for a Docker
here, and `sync` brings back the few files a run on this Mac has to read: the
disposable credentials, and what the seed wrote about its worlds.

The connection is this machine's, so every worktree shares it: it lives in the
main checkout's `.ai/testlab/remote`. A lease belongs to one checkout, which is
where one piece of work happens, so two agents never use each other's.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any

import houses

REPO_ROOT = houses.REPO_ROOT
HOUSE = houses.CURRENT
#: One lease per house: holding one says nothing about another.
LEASE_FILE = REPO_ROOT / ".ai" / (
    f"testlab-lease.{HOUSE.name}.json" if HOUSE.small else "testlab-lease.json"
)
LEASE_HEADER = "X-Testlab-Lease"

#: What a run on another machine reads from the lab's state. A closed list: the
#: control plane serves these names and nothing else.
STATE_FILES = (
    "credentials.env",
    "world.json",
    "seerr-world.json",
    "seerr-sara.json",
    "plex-media.json",
    "forge/release.json",
    "radarr/config.xml",
    "sonarr/config.xml",
    "lidarr/config.xml",
    "readarr/config.xml",
    "prowlarr/config.xml",
    "npm-lab.json",
    "backup/dockge_lab/state.json",
)

#: Which of them a scenario writes, or takes away.
SCENARIO_FILES = (
    "seerr-world.json",
    "plex-media.json",
    "npm-lab.json",
    "backup/dockge_lab/state.json",
)

#: The commands the lab's own machine runs. The others belong to this one.
FORWARDED = frozenset(
    {
        "up",
        "down",
        "status",
        "seed",
        "doctor",
        "proxies",
        "snapshot",
        "reset",
        "scenario",
        "fault",
        "restart",
        "rotate",
    }
)


class RemoteError(RuntimeError):
    pass


def folder() -> Path:
    """Where this machine keeps its connection to the lab."""
    named = os.environ.get("CUPOLA_TESTLAB_REMOTE_DIR", "").strip()
    if named:
        return Path(named)
    main = REPO_ROOT
    try:
        common = subprocess.run(
            ["git", "rev-parse", "--path-format=absolute", "--git-common-dir"],
            cwd=REPO_ROOT,
            text=True,
            capture_output=True,
            timeout=30,
        )
        if common.returncode == 0:
            main = Path(common.stdout.strip()).parent
    except FileNotFoundError:
        # The lab's own machine has the code and no git.
        pass
    return main / ".ai" / "testlab" / "remote"


def write_private(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name(f".{path.name}.tmp")
    descriptor = os.open(
        temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600
    )
    with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
        handle.write(text)
    temporary.replace(path)


class Remote:
    def __init__(self, url: str, token: str) -> None:
        self.url = url.rstrip("/")
        self._token = token

    @property
    def host(self) -> str:
        """The address the app reaches the house at."""
        if HOUSE.small:
            return str(json.loads(self.call("/status"))["host"])
        return urllib.parse.urlparse(self.url).hostname or ""

    @property
    def away_host(self) -> str:
        """The address the app reaches the house at away from home: the same
        one, on a lab that was given no other."""
        return str(json.loads(self.call("/status")).get("awayHost") or self.host)

    @property
    def base(self) -> str:
        """The house's own place in the control API."""
        return f"{self.url}/houses/{HOUSE.name}" if HOUSE.small else self.url

    @property
    def state_dir(self) -> Path:
        return folder() / (
            f"houses/{HOUSE.name}/state" if HOUSE.small else "state"
        )

    # -- the connection

    @classmethod
    def load(cls) -> Remote | None:
        path = folder() / "remote.json"
        if not path.is_file():
            return None
        try:
            stored = json.loads(path.read_text(encoding="utf-8"))
            return cls(stored["url"], stored["token"])
        except (OSError, ValueError, KeyError) as error:
            raise RemoteError(f"{path} cannot be read: {error}") from error

    def save(self) -> None:
        write_private(
            folder() / "remote.json",
            json.dumps({"url": self.url, "token": self._token}) + "\n",
        )

    @staticmethod
    def forget() -> bool:
        # Only what `connect` and `sync` wrote: the folder can be named by the
        # environment, and nothing else in it is this module's.
        connection = folder() / "remote.json"
        if not connection.exists():
            return False
        connection.unlink()
        shutil.rmtree(folder() / "state", ignore_errors=True)
        shutil.rmtree(folder() / "houses", ignore_errors=True)
        for lease in LEASE_FILE.parent.glob("testlab-lease*.json"):
            lease.unlink()
        return True

    # -- the calls

    def call(
        self,
        path: str,
        payload: dict[str, Any] | None = None,
        *,
        timeout: float = 30,
    ) -> bytes:
        headers = {"Authorization": f"Bearer {self._token}"}
        lease = held_lease()
        if lease:
            headers[LEASE_HEADER] = lease
        data = None
        if payload is not None:
            data = json.dumps(payload).encode()
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(
            f"{self.base}{path}", data=data, headers=headers
        )
        try:
            with urllib.request.urlopen(request, timeout=timeout) as answer:
                return answer.read()
        except urllib.error.HTTPError as error:
            body = error.read()
            try:
                message = str(json.loads(body)["error"])
            except (ValueError, KeyError, TypeError):
                message = f"HTTP {error.code}"
            raise RemoteError(message) from error
        except (urllib.error.URLError, TimeoutError, OSError) as error:
            raise RemoteError(
                f"the lab at {self.url} did not answer: {error}. Is its "
                "machine on?"
            ) from error

    def command(
        self, name: str, arguments: list[str], *, timeout: float = 1800
    ) -> dict[str, Any]:
        return json.loads(
            self.call(
                "/command",
                {"command": name, "arguments": arguments},
                timeout=timeout,
            )
        )

    def app_config(self, profile: str) -> dict[str, Any]:
        self.command("app-config", [profile], timeout=120)
        query = urllib.parse.urlencode({"profile": profile})
        return json.loads(self.call(f"/app-config?{query}"))

    def sync(self) -> list[str]:
        """Bring the state a run here reads, whole or not at all."""
        found = self._fetch(STATE_FILES)
        if HOUSE.small:
            # The control plane is the big house's; a run here finds both in
            # one file, as it does there.
            found["credentials.env"] = found.get("credentials.env", b"") + (
                f"CUPOLA_TESTLAB_CONTROL_URL={self.base}\n"
                f"CUPOLA_TESTLAB_CONTROL_TOKEN={self._token}\n"
            ).encode()
        target = self.state_dir
        staging = target.with_name(".state-incoming")
        shutil.rmtree(staging, ignore_errors=True)
        for name, body in found.items():
            write_private(staging / name, body.decode("utf-8"))
        shutil.rmtree(target, ignore_errors=True)
        staging.replace(target)
        return list(found)

    def refresh(self, names: tuple[str, ...]) -> None:
        """Bring [names] again, beside whatever else a run here wrote."""
        found = self._fetch(names)
        for name in names:
            if name in found:
                write_private(self.state_dir / name, found[name].decode("utf-8"))
            else:
                (self.state_dir / name).unlink(missing_ok=True)

    def _fetch(self, names: tuple[str, ...]) -> dict[str, bytes]:
        found: dict[str, bytes] = {}
        for name in names:
            query = urllib.parse.urlencode({"name": name})
            try:
                found[name] = self.call(f"/state?{query}")
            except RemoteError as error:
                # A part of the lab that was never seeded has no file. Any
                # other failure is a failure of the sync.
                if str(error) != "no such file":
                    raise
        return found

    # -- the lease of this checkout

    def take(
        self, holder: str, minutes: int, purpose: str, *, wait: float = 0
    ) -> dict[str, Any]:
        """Take the lab for this checkout; [wait] seconds for it to be free."""
        deadline = time.monotonic() + wait
        while True:
            try:
                answer = self.command(
                    "lease", ["take", holder, str(minutes), purpose], timeout=30
                )
                break
            except RemoteError:
                if time.monotonic() >= deadline:
                    raise
                time.sleep(5)
        write_private(
            LEASE_FILE, json.dumps({"lease": answer.pop("lease")}) + "\n"
        )
        if HOUSE.small:
            # Up only while somebody has it: from now, that is this checkout.
            self.command("up", [])
        return answer

    def release(self) -> dict[str, Any]:
        try:
            return self.command("lease", ["release"], timeout=30)
        finally:
            LEASE_FILE.unlink(missing_ok=True)


def held_lease() -> str:
    """The key this checkout holds, or ''. The environment wins over the file."""
    named = os.environ.get("CUPOLA_TESTLAB_LEASE", "").strip()
    if named:
        return named
    try:
        return str(json.loads(LEASE_FILE.read_text(encoding="utf-8"))["lease"])
    except (OSError, ValueError, KeyError):
        return ""
