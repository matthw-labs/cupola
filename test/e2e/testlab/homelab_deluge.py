"""Deluge as somebody leaves it: see `homelab.py`, which this is a part of.

Nothing here comes from a real swarm. The content is made on the spot, and the
only peer is the house's own Transmission, which gives a few kilobytes a second.
"""

from __future__ import annotations

import base64
import random
import urllib.request
from typing import Any

import library_files
from scenarios.base import ScenarioError, request, require_ok
from small_house import SmallHouse, torrent_of

PASSWORD = "deluge"
PEER_PORT = 51414
#: The big house's indexer, which is a tracker too: what makes Deluge and its peer
#: find each other again at every start.
TRACKER_PORT = 8088
PEER_KB_S = 6

SEEDING = "debian-13.2-netinst.iso"
COMING_DOWN = "Blender.Open.Movies.Collection.2160p"
STOPPED = "archlinux-2026.12.01.iso"
#: Deluge runs as a person who may not write there.
REFUSED = "family-videos-backup.tar"
CLOSED_FOLDER = "/root/backup"

#: Each torrent, by the state Deluge must give it.
STATES = {
    SEEDING: "Seeding",
    COMING_DOWN: "Downloading",
    STOPPED: "Paused",
    REFUSED: "Error",
}
SIZES = {SEEDING: 1 << 20, COMING_DOWN: 64 << 20, STOPPED: 3 << 20, REFUSED: 1 << 20}
LABEL = "linux"


class Deluge:
    """The Web UI's JSON-RPC, with its daemon behind it."""

    def __init__(self, house: SmallHouse) -> None:
        self.address = house.address("deluge")
        self.opener = urllib.request.build_opener(
            urllib.request.HTTPCookieProcessor()
        )
        if self("auth.login", PASSWORD) is not True:
            raise ScenarioError("Deluge did not take its password")
        if not self("web.connected"):
            self("web.connect", self("web.get_hosts")[0][0])

    def __call__(self, method: str, *params: Any) -> Any:
        status, body = request(
            f"{self.address}/json",
            method="POST",
            payload={"method": method, "params": params, "id": 1},
            opener=self.opener,
            timeout=30,
        )
        require_ok(status, body, f"Deluge's {method}")
        if body.get("error"):
            raise ScenarioError(f"Deluge's {method}: {body['error']}")
        return body["result"]

    def states(self) -> dict[str, str]:
        rows = self("core.get_torrents_status", {}, ["name", "state"])
        return {row["name"]: row["state"] for row in rows.values()}

    def speed(self, name: str) -> int:
        rows = self("core.get_torrents_status", {"name": name}, ["download_payload_rate"])
        return max((row["download_payload_rate"] for row in rows.values()), default=0)


def content_of(name: str) -> bytes:
    """Always the same bytes for a name, so a torrent is always the same one."""
    return random.Random(name).randbytes(SIZES[name])


class Peer:
    def __init__(self, house: SmallHouse) -> None:
        self.address = f"http://{house.house.address}:9091/transmission/rpc"
        self.session = ""

    def __call__(self, method: str, **arguments: Any) -> Any:
        payload = {"method": method, "arguments": arguments}
        for _ in range(2):
            status, body = request(
                self.address,
                method="POST",
                payload=payload,
                headers={"X-Transmission-Session-Id": self.session},
            )
            if status != 409:
                break
            # Its first answer to anybody is a refusal that carries the session.
            self.session = str(body).split("X-Transmission-Session-Id: ")[1].split("<")[0]
        require_ok(status, body, f"the peer's {method}")
        return body["arguments"]


def make(house: SmallHouse) -> dict[str, str]:
    peer = Peer(house)
    peer(
        "session-set",
        **{
            "peer-port": PEER_PORT,
            "dht-enabled": False,
            "lpd-enabled": False,
            "pex-enabled": False,
            "speed-limit-up": PEER_KB_S,
            "speed-limit-up-enabled": True,
        },
    )
    deluge = Deluge(house)
    deluge("core.set_config", {"dht": False, "lsd": False, "upnp": False, "natpmp": False})
    deluge("core.enable_plugin", "Label")
    tracker = f"http://{house.house.address}:{TRACKER_PORT}/announce"
    hashes = {}
    for name in STATES:
        content = content_of(name)
        torrent = base64.b64encode(torrent_of(name, content, tracker)).decode()
        if name == SEEDING:
            put(house, "downloads", name, content)
        if name in (COMING_DOWN, REFUSED):
            put(house, "peer/downloads", name, content)
            peer("torrent-add", metainfo=torrent, **{"download-dir": "/downloads"})
        options = {
            "add_paused": name == STOPPED,
            "download_location": CLOSED_FOLDER if name == REFUSED else "/downloads",
        }
        hashes[name] = deluge("core.add_torrent_file", f"{name}.torrent", torrent, options)
    library_files.wait_for(
        "Deluge's labels", lambda: _labelled(deluge, hashes[SEEDING]), 30
    )

    library_files.wait_for(
        "Deluge's four torrents",
        lambda: deluge.states() == STATES and deluge.speed(COMING_DOWN) > 0,
        120,
    )
    return {"CUPOLA_TESTLAB_DELUGE_PASSWORD": PASSWORD}


def put(house: SmallHouse, folder: str, name: str, content: bytes) -> None:
    target = house.state / folder / name
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(content)


def _labelled(deluge: Deluge, torrent: str) -> bool:
    try:
        if LABEL not in deluge("label.get_labels"):
            deluge("label.add", LABEL)
        deluge("label.set_torrent", torrent, LABEL)
    except ScenarioError:
        # The plugin is on its way.
        return False
    return True


def check(house: SmallHouse) -> list[str]:
    states = Deluge(house).states()
    return [
        f"Deluge has {name} as {states.get(name, 'nothing')}, not {expected}"
        for name, expected in STATES.items()
        if states.get(name) != expected
    ]
