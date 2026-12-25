"""What the scripts that make a small house share: its addresses and its keys."""

from __future__ import annotations

import hashlib
import json
import re
import time
from collections.abc import Iterable
from typing import Any

import houses
from scenarios.base import ScenarioError


class SmallHouse:
    def __init__(self, name: str) -> None:
        self.house = houses.HOUSES[name]
        self.state = self.house.root / "state"
        self.credentials = self.state / "credentials.env"

    def address(self, service: str) -> str:
        port = self.house.services[service]
        scheme = "https" if service in self.house.secure else "http"
        return f"{scheme}://{self.house.address}:{port}"

    def key_of(self, service: str) -> str:
        """The key [service] made for itself, or '' before its first start."""
        if service == "seerr":
            path = self.state / "seerr" / "settings.json"
            if not path.is_file():
                return ""
            main = json.loads(path.read_text(encoding="utf-8")).get("main") or {}
            return str(main.get("apiKey") or "")
        path = self.state / service / "config.xml"
        if not path.is_file():
            return ""
        found = re.search(
            r"<ApiKey>([^<]+)</ApiKey>", path.read_text(encoding="utf-8")
        )
        return found[1] if found else ""

    def wait_for_keys(self, services: Iterable[str]) -> dict[str, str]:
        services = tuple(services)
        deadline = time.monotonic() + 60
        while missing := [name for name in services if not self.key_of(name)]:
            if time.monotonic() > deadline:
                raise ScenarioError(f"no key was made by {', '.join(missing)}")
            time.sleep(2)
        return {name: self.key_of(name) for name in services}

    def write_down(self, values: dict[str, str]) -> None:
        self.credentials.touch(mode=0o600)
        self.credentials.chmod(0o600)
        self.credentials.write_text(
            "".join(f"{name}={value}\n" for name, value in values.items()),
            encoding="utf-8",
        )

    def written(self) -> dict[str, str]:
        if not self.credentials.is_file():
            return {}
        lines = self.credentials.read_text(encoding="utf-8").splitlines()
        return dict(line.split("=", 1) for line in lines if "=" in line)


def variable(service: str) -> str:
    return f"CUPOLA_TESTLAB_{service.replace('-', '_').upper()}_API_KEY"


def bencode(value: Any) -> bytes:
    if isinstance(value, int):
        return b"i%de" % value
    if isinstance(value, str):
        value = value.encode()
    if isinstance(value, bytes):
        return b"%d:%s" % (len(value), value)
    if isinstance(value, list):
        return b"l%se" % b"".join(bencode(item) for item in value)
    return b"d%se" % b"".join(
        bencode(key) + bencode(value[key]) for key in sorted(value)
    )


def torrent_of(name: str, content: bytes, tracker: str = "") -> bytes:
    """A torrent of one file, which only [tracker] knows the peers of."""
    piece = 16_384
    pieces = b"".join(
        hashlib.sha1(content[at : at + piece]).digest()
        for at in range(0, len(content), piece)
    )
    info = {"length": len(content), "name": name, "piece length": piece,
            "pieces": pieces, "private": 1}
    return bencode({"info": info, **({"announce": tracker} if tracker else {})})
