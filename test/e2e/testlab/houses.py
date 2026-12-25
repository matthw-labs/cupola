"""The houses of the lab: one household each, with its own services and state.

The big house is the lab as it always was: every service, its fault layer, its
seeded world. A small house is what the big one cannot be at the same time, like
a stack nobody has configured yet. Each has its own Compose project, state
folder, `golden` snapshot and lease, so two runs in two houses never meet.

A small house is one machine, the way it is at somebody's home: its services
share one address and keep the ports their documentation names. It publishes
nothing on the host, whose ports are the big house's:

* the lab's own scripts reach it at [House.address], on its Docker network;
* the app reaches it at `CUPOLA_TESTLAB_HOUSE_HOST`, a second address of the
  lab's machine that `server/lab.sh` asks the router for and leads there. On a
  Mac there is none: the app is given the Docker address, which OrbStack leads
  to by its own account. That road has not been tried yet.

A small house is up only while somebody has it. They all have the same address,
so one is up at a time, beside the big one.

`CUPOLA_TESTLAB_HOUSE` says which house a process works on, and the
`--house` option of `testlab.py` sets it.
"""

from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path

import lab_place

REPO_ROOT = Path(__file__).resolve().parents[3]
LAB_ROOT = (REPO_ROOT / ".ai" / "testlab").resolve()

BIG = "big"


@dataclass(frozen=True)
class House:
    name: str
    title: str
    compose: str
    #: The Compose profiles that make the house.
    profiles: tuple[str, ...] = ()
    #: Its one address on the lab's machine. The big house has the loopback.
    address: str = lab_place.LOOPBACK
    #: The port of each service of a small house, by the app's service key.
    services: dict[str, int] = field(default_factory=dict)
    #: The ones that answer on https, with a certificate of their own.
    secure: tuple[str, ...] = ()
    #: The ones that are no service of its Compose file: they run in a Docker of
    #: the house's own, on the machine they manage.
    on_its_docker: tuple[str, ...] = ()
    #: The services of its Compose file the app is never told of.
    beneath: tuple[str, ...] = ()
    #: The script that fills a small house, and reads it back with `--check`.
    seed: str = ""
    #: What a service has to find at its first start: a file of the state, and
    #: the tracked one it is a copy of.
    finds: dict[str, str] = field(default_factory=dict)
    #: The app's profiles that live here (see `app_config.py`).
    app_profiles: tuple[str, ...] = ()
    #: The UI journeys that need this house, by file.
    journeys: tuple[str, ...] = ()
    #: The e2e tests with no screen that need this house, by file.
    e2e: tuple[str, ...] = ()

    @property
    def small(self) -> bool:
        return self.name != BIG

    @property
    def project(self) -> str:
        project = os.environ.get("CUPOLA_TESTLAB_PROJECT", "cupola-testlab")
        return f"{project}-{self.name}" if self.small else project

    @property
    def root(self) -> Path:
        """Where its state, its snapshots and its lease are."""
        return LAB_ROOT / "houses" / self.name if self.small else LAB_ROOT

    @property
    def app_host(self) -> str:
        """The address the app is given."""
        if not self.small:
            return lab_place.APP_HOST
        return lab_place.HOUSE_HOST or self.address


HOUSES = {
    house.name: house
    for house in (
        House(
            name=BIG,
            title="Every service, seeded",
            compose="docker-compose.testlab.yml",
            profiles=("core", "downloads", "media", "infra", "protocol-mocks"),
            app_profiles=("P1", "P2", "P4", "P5", "P6", "P7", "P8", "P9", "P10"),
        ),
        House(
            name="first-day",
            title="Radarr, Sonarr and Seerr, just installed",
            compose="test/e2e/testlab/compose/first-day.yml",
            address="10.87.1.10",
            services={"radarr": 7878, "sonarr": 8989, "seerr": 5055},
            seed="first_day.py",
            app_profiles=("P3",),
            journeys=("first_day",),
        ),
        House(
            name="old",
            title="The versions of one to three years ago, used every day",
            compose="test/e2e/testlab/compose/old.yml",
            address="10.87.1.10",
            services={
                "radarr": 7878,
                "sonarr": 8989,
                "qbittorrent": 8080,
                "jellyfin": 8096,
                "seerr": 5055,
                "unraid": 80,
            },
            seed="old_versions.py",
            finds={
                "qbittorrent/qBittorrent/qBittorrent.conf": (
                    "test/e2e/testlab/seed/qbittorrent/qBittorrent/qBittorrent.conf"
                ),
            },
            app_profiles=("OLD",),
            e2e=("old_versions",),
        ),
        House(
            name="homelab",
            title="Proxmox, a Docker host under four managers, and Deluge",
            compose="test/e2e/testlab/compose/homelab.yml",
            address="10.87.1.10",
            services={
                "proxmox": 8006,
                "portainer": 9443,
                "dockhand": 3000,
                "komodo": 9120,
                "arcane": 3552,
                "arcane-2": 3562,
                "deluge": 8112,
            },
            secure=("proxmox", "portainer"),
            on_its_docker=("portainer", "dockhand", "komodo", "arcane", "arcane-2"),
            beneath=("docker", "peer", "tracker"),
            seed="homelab.py",
            app_profiles=("LAB",),
            journeys=("homelab",),
            e2e=("containers", "proxmox", "deluge"),
        ),
        House(
            name="hoard",
            title="Five thousand movies, 48,000 episodes, and a queue without end",
            compose="test/e2e/testlab/compose/hoard.yml",
            address="10.87.1.10",
            services={"radarr": 7878, "sonarr": 8989, "qbittorrent": 8080},
            seed="hoard.py",
            finds={
                "qbittorrent/qBittorrent/qBittorrent.conf": (
                    "test/e2e/testlab/seed/qbittorrent/qBittorrent/qBittorrent.conf"
                ),
            },
            app_profiles=("HOARD",),
            journeys=("hoard",),
            e2e=("hoard",),
        ),
        House(
            name="double",
            title="Two Radarr and two Sonarr, one SABnzbd and one Plex",
            compose="test/e2e/testlab/compose/double.yml",
            address="10.87.1.10",
            services={
                "radarr": 7878,
                "radarr-4k": 7879,
                "sonarr": 8989,
                "sonarr-anime": 8990,
                "sabnzbd": 8080,
                "plex": 32400,
            },
            beneath=("feed",),
            seed="double.py",
            finds={
                "sabnzbd/sabnzbd.ini": "test/e2e/seed/sabnzbd/sabnzbd.ini",
            },
            app_profiles=("DOUBLE",),
            journeys=("double",),
            e2e=("double",),
        ),
    )
}


def named(name: str) -> House:
    if name not in HOUSES:
        raise SystemExit(
            f"testlab: no house named {name!r}; there are: {', '.join(HOUSES)}"
        )
    return HOUSES[name]


#: The house this process works on.
CURRENT = named(os.environ.get("CUPOLA_TESTLAB_HOUSE", "").strip() or BIG)


def environment(name: str) -> dict[str, str]:
    """The environment of a process that works on the house [name]."""
    house = named(name)
    values = {**os.environ, "CUPOLA_TESTLAB_HOUSE": house.name}
    # The state of one house is never another's, whoever named it.
    values.pop("CUPOLA_TESTLAB_STATE_DIR", None)
    if house.small:
        values["CUPOLA_TESTLAB_STATE_DIR"] = str(house.root / "state")
    return values
