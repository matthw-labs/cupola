#!/usr/bin/env python3
"""The house nobody updates: old releases, set up and lived in.

Every service of `compose/old.yml` is a version somebody still runs, and each
says something in a way today's no longer does: qBittorrent 4 pauses where 5
stops, Overseerr knows no media server but Plex, an old Unraid API refuses a
whole question over one field it has not got. So the house is not empty, as the
first day's is: it holds what a screen needs to show those differences.

* Radarr 4 and Sonarr 3: a folder each, five movies of which two have a file,
  one series, and qBittorrent as their client. No indexer, so their own health
  check fails;
* qBittorrent 4: a torrent that seeds, one finished and paused, one paused
  before it began, which are three words version 5 changed;
* Jellyfin 10.10: the two movies, in one library;
* Overseerr: an owner, a member who may only ask, both arrs, and one request
  that waits.

    python3 test/e2e/testlab/testlab.py --house old build-house
    python3 test/e2e/testlab/old_versions.py --check   # what the doctor runs
"""

from __future__ import annotations

import argparse
import hashlib
import http.cookiejar
import json
import secrets
import subprocess
import time
import urllib.parse
import urllib.request
from collections.abc import Callable
from pathlib import Path
from typing import Any

import library_files
from scenarios.base import ScenarioError, request, require_ok
from small_house import SmallHouse, variable

HOUSE = SmallHouse("old")
ARRS = ("radarr", "sonarr")

#: The releases the house is about, as each service names its own.
VERSIONS = {
    "radarr": "4.7.5.",
    "sonarr": "3.0.10.",
    "qbittorrent": "v4.6.7",
    "jellyfin": "10.10.7",
    "seerr": "1.35.0",
}

#: The two with a file first, by TMDB id.
MOVIES = {550: "Fight Club", 603: "The Matrix", 155: "The Dark Knight",
          27205: "Inception", 680: "Pulp Fiction"}
WITH_FILE = 2
SERIES = 81189  # Breaking Bad, by TVDB id
#: Not in Radarr, so the request for it is a real one.
ASKED_FOR = 238

QBITTORRENT_USER = "admin"
QBITTORRENT_PASSWORD = "cupola-pass"
JELLYFIN_USER = "owner"
JELLYFIN_CLIENT = (
    'MediaBrowser Client="Cupola", Device="Cupola TestLab", '
    'DeviceId="cupola-testlab", Version="1.0"'
)
OWNER = "owner@example.test"
MEMBER = "anna@example.test"
REQUEST_ONLY = 32

#: What version 4 calls the three torrents.
TORRENTS = {
    "Seeding": ("stalledUP", "uploading", "queuedUP", "forcedUP"),
    "Finished and paused": ("pausedUP",),
    "Paused before it began": ("pausedDL",),
}


def wait_for(what: str, probe: Callable[[], Any], seconds: float = 90) -> Any:
    return library_files.wait_for(what, probe, seconds)


def ask(
    service: str,
    path: str,
    what: str,
    payload: Any = None,
    method: str = "",
    headers: dict[str, str] | None = None,
) -> Any:
    status, body = request(
        f"{HOUSE.address(service)}{path}",
        method=method or ("GET" if payload is None else "POST"),
        payload=payload,
        headers=headers,
        timeout=60,
    )
    require_ok(status, body, what)
    return body


# ------------------------------------------------------------------- the arrs


def arr(service: str, path: str, what: str, payload: Any = None, method: str = "") -> Any:
    headers = {"X-Api-Key": HOUSE.key_of(service)}
    return ask(service, f"/api/v3{path}", what, payload, method, headers)


def client_of(service: str) -> dict[str, Any]:
    """qBittorrent, as [service] files it: its own form, filled in."""
    schema = arr(service, "/downloadclient/schema", f"{service}'s clients")
    form = next(item for item in schema if item["implementation"] == "QBittorrent")
    values = {
        "host": "127.0.0.1",
        "port": HOUSE.house.services["qbittorrent"],
        "username": QBITTORRENT_USER,
        "password": QBITTORRENT_PASSWORD,
    }
    for field in form["fields"]:
        if field["name"] in values:
            field["value"] = values[field["name"]]
    return {**form, "name": "qBittorrent", "enable": True}


def make_arrs() -> None:
    folders = {"radarr": "/media/movies", "sonarr": "/media/series"}
    for service, folder in folders.items():
        (HOUSE.state / folder.lstrip("/")).mkdir(parents=True, exist_ok=True)
        arr(service, "/rootfolder", f"{service}'s folder", {"path": folder})
        arr(service, "/downloadclient", f"{service}'s client", client_of(service))

    for number, tmdb_id in enumerate(MOVIES):
        found = arr("radarr", f"/movie/lookup/tmdb?tmdbId={tmdb_id}", "a movie")
        movie = arr(
            "radarr",
            "/movie",
            f"adding {MOVIES[tmdb_id]}",
            {
                **found,
                "qualityProfileId": 1,
                "rootFolderPath": folders["radarr"],
                "monitored": True,
                "minimumAvailability": "released",
                "addOptions": {"searchForMovie": False},
            },
        )
        if number < WITH_FILE:
            folder = HOUSE.state / str(movie["path"]).lstrip("/")
            library_files.make_video(folder / f"{folder.name}.mp4")
            command = {"name": "RescanMovie", "movieId": movie["id"]}
            arr("radarr", "/command", "a rescan", command)
    wait_for("Radarr taking the files", lambda: with_file() == WITH_FILE)

    found = arr("sonarr", f"/series/lookup?term=tvdb%3A{SERIES}", "a series")[0]
    arr(
        "sonarr",
        "/series",
        "adding the series",
        {
            **found,
            "qualityProfileId": 1,
            "languageProfileId": 1,
            "rootFolderPath": folders["sonarr"],
            "monitored": True,
            "seasonFolder": True,
            "addOptions": {"searchForMissingEpisodes": False},
        },
    )
    wait_for("Sonarr reading the episodes", episodes)


def with_file() -> int:
    movies = arr("radarr", "/movie", "Radarr's movies")
    return sum(1 for movie in movies if movie.get("hasFile"))


def episodes() -> int:
    series = arr("sonarr", "/series", "Sonarr's series")
    if not series:
        return 0
    return int((series[0].get("statistics") or {}).get("totalEpisodeCount") or 0)


# ---------------------------------------------------------------- qBittorrent


def bencode(value: Any) -> bytes:
    if isinstance(value, int):
        return b"i%de" % value
    if isinstance(value, str):
        value = value.encode()
    if isinstance(value, bytes):
        return b"%d:%s" % (len(value), value)
    return b"d%se" % b"".join(
        bencode(key) + bencode(value[key]) for key in sorted(value)
    )


def torrent_of(name: str, content: bytes) -> bytes:
    """A torrent of one small file, with no tracker to ask."""
    piece = 16_384
    pieces = b"".join(
        hashlib.sha1(content[at : at + piece]).digest()
        for at in range(0, len(content), piece)
    )
    info = {"length": len(content), "name": name, "piece length": piece,
            "pieces": pieces, "private": 1}
    return bencode({"info": info})


class Torrents:
    def __init__(self) -> None:
        self.address = HOUSE.address("qbittorrent")
        jar = http.cookiejar.CookieJar()
        self.opener = urllib.request.build_opener(
            urllib.request.HTTPCookieProcessor(jar)
        )
        login = {"username": QBITTORRENT_USER, "password": QBITTORRENT_PASSWORD}
        if self.post("auth/login", login) != "Ok.":
            raise ScenarioError("qBittorrent did not take its password")

    def _send(self, path: str, **how: Any) -> Any:
        status, body = request(
            f"{self.address}/api/v2/{path}", opener=self.opener, **how
        )
        require_ok(status, body, f"qBittorrent's {path}")
        return body

    def post(self, path: str, form: dict[str, str]) -> Any:
        kind = {"Content-Type": "application/x-www-form-urlencoded"}
        body = urllib.parse.urlencode(form).encode()
        return self._send(path, method="POST", payload=body, headers=kind)

    def add(self, name: str, content: bytes, *, there: bool, paused: bool) -> None:
        if there:
            target = HOUSE.state / "downloads" / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(content)
        boundary = secrets.token_hex(16)
        parts = [
            f'--{boundary}\r\nContent-Disposition: form-data; name="{field}"'
            f"\r\n\r\n{value}\r\n".encode()
            for field, value in {
                "savepath": "/downloads",
                "paused": str(paused).lower(),
            }.items()
        ]
        parts.append(
            f'--{boundary}\r\nContent-Disposition: form-data; name="torrents"; '
            f'filename="a.torrent"\r\nContent-Type: application/x-bittorrent'
            "\r\n\r\n".encode()
            + torrent_of(name, content)
            + f"\r\n--{boundary}--\r\n".encode()
        )
        self._send(
            "torrents/add",
            method="POST",
            payload=b"".join(parts),
            headers={"Content-Type": f"multipart/form-data; boundary={boundary}"},
        )

    def states(self) -> dict[str, str]:
        return {
            Path(item["name"]).stem: item["state"]
            for item in self._send("torrents/info")
        }

    def version(self) -> str:
        return str(self._send("app/version"))


def make_torrents() -> None:
    torrents = Torrents()
    seeding, finished, waiting = TORRENTS
    torrents.add(f"{seeding}.bin", b"seeding" * 9000, there=True, paused=False)
    torrents.add(f"{finished}.bin", b"finished" * 9000, there=True, paused=False)
    torrents.add(f"{waiting}.bin", b"waiting" * 9000, there=False, paused=True)
    wait_for(
        "qBittorrent finding the two files",
        lambda: torrents.states().get(finished) in TORRENTS[seeding],
    )
    hashes = {
        Path(item["name"]).stem: item["hash"]
        for item in torrents._send("torrents/info")
    }
    # Version 4's own word: `torrents/stop` is not there to be asked.
    torrents.post("torrents/pause", {"hashes": hashes[finished]})
    wait_for("the three torrents", lambda: not wrong_torrents(torrents))


def wrong_torrents(torrents: Torrents) -> list[str]:
    states = torrents.states()
    return [
        f"the torrent {name!r} is {states.get(name)}"
        for name, words in TORRENTS.items()
        if states.get(name) not in words
    ]


# ------------------------------------------------------------------- Jellyfin


def make_jellyfin() -> dict[str, str]:
    password = secrets.token_urlsafe(12)
    language = {"UICulture": "en-US", "MetadataCountryCode": "US",
                "PreferredMetadataLanguage": "en"}
    ask("jellyfin", "/Startup/Configuration", "Jellyfin's setup", language)
    ask("jellyfin", "/Startup/User", "Jellyfin's first user")
    user = {"Name": JELLYFIN_USER, "Password": password}
    ask("jellyfin", "/Startup/User", "Jellyfin's owner", user)
    ask("jellyfin", "/Startup/Complete", "the end of the setup", method="POST")
    signed_in = ask(
        "jellyfin",
        "/Users/AuthenticateByName",
        "signing in to Jellyfin",
        {"Username": JELLYFIN_USER, "Pw": password},
        headers={"Authorization": JELLYFIN_CLIENT},
    )
    session = {
        "Authorization": f'{JELLYFIN_CLIENT}, Token="{signed_in["AccessToken"]}"'
    }
    library = urllib.parse.urlencode(
        {"name": "Movies", "collectionType": "movies", "paths": "/media/movies",
         "refreshLibrary": "true"}
    )
    ask("jellyfin", f"/Library/VirtualFolders?{library}", "the library", {},
        headers=session)
    ask("jellyfin", "/Auth/Keys?app=Cupola", "a key for the app", method="POST",
        headers=session)
    keys = ask("jellyfin", "/Auth/Keys", "Jellyfin's keys", headers=session)
    key = keys["Items"][0]["AccessToken"]
    wait_for("Jellyfin reading the movies", lambda: jellyfin_movies(key) == WITH_FILE)
    return {
        "CUPOLA_TESTLAB_JELLYFIN_TOKEN": key,
        "CUPOLA_TESTLAB_JELLYFIN_USER_ID": signed_in["User"]["Id"],
        "CUPOLA_TESTLAB_JELLYFIN_USERNAME": JELLYFIN_USER,
        "CUPOLA_TESTLAB_JELLYFIN_PASSWORD": password,
    }


def jellyfin_movies(key: str) -> int:
    counts = ask("jellyfin", "/Items/Counts", "Jellyfin's counts",
                 headers={"Authorization": f'MediaBrowser Token="{key}"'})
    return int(counts["MovieCount"])


# ------------------------------------------------------------------ Overseerr

#: Overseerr's first owner comes from a Plex account, which a lab has not got.
#: What that sign-in leaves behind is one row, written with Overseerr's own
#: tools; from there on everything goes through its API.
FIRST_OWNER = """
const { Database } = require('sqlite3');
const bcrypt = require('bcrypt');
const [email, password] = process.argv.slice(1);
const db = new Database('/app/config/db/db.sqlite3');
db.run(
  `INSERT INTO user (id, email, username, password, permissions, userType,
                     avatar) VALUES (1, ?, 'Owner', ?, 2, 2, '/os_logo_square.png')`,
  [email, bcrypt.hashSync(password, 12)],
  (error) => { if (error) { console.error(error.message); process.exit(1); } },
);
db.close();
"""


def overseerr(path: str, what: str, payload: Any = None, method: str = "") -> Any:
    headers = {"X-Api-Key": HOUSE.key_of("seerr")}
    return ask("seerr", f"/api/v1{path}", what, payload, method, headers)


def make_overseerr() -> dict[str, str]:
    owner, member = secrets.token_urlsafe(12), secrets.token_urlsafe(12)
    container = f"{HOUSE.house.project}-seerr-1"
    made = subprocess.run(
        ["docker", "exec", "-i", "-w", "/app", container, "node", "-e",
         FIRST_OWNER, OWNER, owner],
        text=True,
        capture_output=True,
    )
    if made.returncode != 0:
        raise ScenarioError(f"Overseerr's owner: {made.stderr.strip()[-300:]}")

    for service, folder in {"radarr": "/media/movies", "sonarr": "/media/series"}.items():
        server = {
            "name": service.capitalize(),
            "hostname": "127.0.0.1",
            "port": HOUSE.house.services[service],
            "apiKey": HOUSE.key_of(service),
            "useSsl": False,
            "baseUrl": "",
            "activeProfileId": 1,
            "activeProfileName": "Any",
            "activeDirectory": folder,
            "is4k": False,
            "isDefault": True,
            "syncEnabled": True,
            "preventSearch": True,
        }
        if service == "radarr":
            server["minimumAvailability"] = "released"
        else:
            server.update(activeLanguageProfileId=1, enableSeasonFolders=True)
        overseerr(f"/settings/{service}", f"Overseerr's {service}", server)
    overseerr("/settings/main", "signing in by email", {"localLogin": True})
    overseerr("/settings/initialize", "the end of the setup", method="POST")

    anna = overseerr(
        "/user",
        "Anna's account",
        {"email": MEMBER, "username": "Anna", "password": member,
         "permissions": REQUEST_ONLY},
    )
    overseerr(f"/user/{anna['id']}/settings/permissions", "what Anna may do",
              {"permissions": REQUEST_ONLY})
    headers = {"X-Api-Key": HOUSE.key_of("seerr"), "X-API-User": str(anna["id"])}
    ask("seerr", "/api/v1/request", "Anna's request",
        {"mediaType": "movie", "mediaId": ASKED_FOR}, headers=headers)
    return {
        "CUPOLA_TESTLAB_SEERR_OWNER_EMAIL": OWNER,
        "CUPOLA_TESTLAB_SEERR_OWNER_PASSWORD": owner,
        "CUPOLA_TESTLAB_SEERR_REQUESTER_EMAIL": MEMBER,
        "CUPOLA_TESTLAB_SEERR_REQUESTER_PASSWORD": member,
    }


# -------------------------------------------------------------- the whole house


def make() -> None:
    keys = HOUSE.wait_for_keys((*ARRS, "seerr"))
    make_arrs()
    print("[testlab] old: the arrs have their library")
    make_torrents()
    print("[testlab] old: qBittorrent has its three torrents")
    written = {variable(name): key for name, key in keys.items()}
    written.update(
        {
            variable("unraid"): "test-key",
            "CUPOLA_TESTLAB_QBITTORRENT_USERNAME": QBITTORRENT_USER,
            "CUPOLA_TESTLAB_QBITTORRENT_PASSWORD": QBITTORRENT_PASSWORD,
        }
    )
    written.update(make_jellyfin())
    print("[testlab] old: Jellyfin reads the movies")
    written.update(make_overseerr())
    print("[testlab] old: Overseerr has an owner, Anna and her request")
    HOUSE.write_down(written)


def check() -> list[str]:
    """What is not as this house should be, in words."""
    known = HOUSE.written()
    torrents = Torrents()
    status = {name: arr(name, "/system/status", f"{name}'s version") for name in ARRS}
    versions = {
        "radarr": status["radarr"]["version"],
        "sonarr": status["sonarr"]["version"],
        "qbittorrent": torrents.version(),
        "jellyfin": ask("jellyfin", "/System/Info/Public", "Jellyfin")["Version"],
        "seerr": overseerr("/status", "Overseerr")["version"],
    }
    wrong = [
        f"{name} is {versions[name]}, not {expected}"
        for name, expected in VERSIONS.items()
        if not versions[name].startswith(expected)
    ]
    movies = arr("radarr", "/movie", "Radarr's movies")
    if {movie["tmdbId"] for movie in movies} != set(MOVIES):
        wrong.append(f"Radarr holds {len(movies)} movies, not {len(MOVIES)}")
    if with_file() != WITH_FILE:
        wrong.append(f"{with_file()} movies have a file, not {WITH_FILE}")
    if not episodes():
        wrong.append("Sonarr has no episodes")
    wrong += wrong_torrents(torrents)
    if jellyfin_movies(known["CUPOLA_TESTLAB_JELLYFIN_TOKEN"]) != WITH_FILE:
        wrong.append("Jellyfin does not read the movies")
    if not overseerr("/settings/public", "Overseerr's settings").get("initialized"):
        wrong.append("Overseerr was never set up")
    waiting = overseerr("/request?filter=pending", "Overseerr's requests")["results"]
    if [row["media"]["tmdbId"] for row in waiting] != [ASKED_FOR]:
        wrong.append(f"{len(waiting)} requests wait in Overseerr, not Anna's one")
    status_code, body = request(
        f"{HOUSE.address('unraid')}/graphql",
        method="POST",
        payload={"query": "query { metrics { cpu { percentTotal } } }"},
        headers={"x-api-key": known[variable("unraid")]},
    )
    if status_code != 400:
        wrong.append(f"Unraid's old API answered {status_code} to metrics: {body}")
    wrong.extend(
        f"{name}'s key is not the one written down"
        for name in (*ARRS, "seerr")
        if known.get(variable(name)) != HOUSE.key_of(name)
    )
    return wrong


def main() -> int:
    parser = argparse.ArgumentParser(description="The house nobody updates.")
    parser.add_argument("--check", action="store_true")
    if parser.parse_args().check:
        wrong = check()
        print("; ".join(wrong) or f"{len(VERSIONS) + 1} old services, lived in")
        return 1 if wrong else 0
    make()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
