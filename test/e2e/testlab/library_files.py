#!/usr/bin/env python3
"""What the libraries hold beyond their titles: files, tracks, and Bazarr.

The seed fills Radarr, Sonarr and Lidarr with titles. Four things came after
that by hand, in the first lab, and survived only in its snapshots: a lab built
from nothing had none of them, and nobody was told. They are made here:

* **two movies with a file**: Fight Club and The Matrix. Radarr reads a bare
  ``.mp4`` as SDTV, which is what puts Fight Club below a cutoff; The Matrix is
  the second title a household can watch, beside Big Buck Bunny, and the one
  Bazarr keeps wanting;
* **the whole album**: Daft Punk's Discovery, track by track. The forge reads
  the tracks from Lidarr, so it can only make them once Lidarr knows the album,
  long after its first run;
* **a history in Sonarr**: an episode imported by hand and deleted again;
* **Bazarr's two sources**: Radarr and Sonarr, one English profile that every
  title takes, and the provider that reads the track inside a file.

Each step can be run again and changes nothing it finds done:

    python3 test/e2e/testlab/library_files.py movies
    python3 test/e2e/testlab/library_files.py album
    python3 test/e2e/testlab/library_files.py history
    python3 test/e2e/testlab/library_files.py bazarr    # after the media
    python3 test/e2e/testlab/library_files.py --check   # what the doctor runs
"""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
import time
import urllib.parse
from pathlib import Path
from typing import Any, Callable

import testlab
from scenarios.base import STATE_ROOT, ScenarioError, request, require_ok

RADARR = "http://127.0.0.1:7878/api/v3"
SONARR = "http://127.0.0.1:8989/api/v3"
LIDARR = "http://127.0.0.1:8686/api/v1"
BAZARR = "http://127.0.0.1:6767/api"
ARR_HEADERS = {"X-Api-Key": "test-key", "Accept": "application/json"}
BAZARR_HEADERS = {"X-API-KEY": "test-key", "Accept": "application/json"}

#: The movies that have a file, by TMDB id.
MOVIES = (550, 603)
#: Bazarr leaves out a video smaller than this.
SMALLEST_VIDEO = 20_480

#: The forge's episode, as its file is named.
EPISODE = "Breaking.Bad.S01E02."

ALBUM_ARTIST = "Daft Punk"
ALBUM = "Discovery"

PROFILE = {
    "profileId": 1,
    "name": "English",
    "cutoff": None,
    "items": [
        {
            "id": 1,
            "language": "en",
            "audio_exclude": "False",
            "audio_only_include": "False",
            "hi": "False",
            "forced": "False",
        }
    ],
    "mustContain": [],
    "mustNotContain": [],
    "originalFormat": 0,
    "tag": None,
}
#: The provider that extracts, and one that has nothing to say about a forged
#: file: a list of one would not show the app a provider that found nothing.
PROVIDERS = ("embeddedsubtitles", "tvsubtitles")


def arr(base: str, path: str, method: str = "GET", payload: Any = None) -> Any:
    status, body = request(
        f"{base}{path}", method=method, payload=payload, headers=ARR_HEADERS
    )
    require_ok(status, body, f"{method} {base}{path}")
    return body


def bazarr(path: str, method: str = "GET", form: Any = None) -> Any:
    headers = dict(BAZARR_HEADERS)
    if form is not None:
        headers["Content-Type"] = "application/x-www-form-urlencoded"
        form = urllib.parse.urlencode(form)
    status, body = request(
        f"{BAZARR}{path}", method=method, payload=form, headers=headers, timeout=60
    )
    require_ok(status, body, f"Bazarr {method} {path}")
    return body


def wait_for(what: str, probe: Callable[[], Any], seconds: float) -> Any:
    deadline = time.monotonic() + seconds
    while True:
        found = probe()
        if found:
            return found
        if time.monotonic() >= deadline:
            raise ScenarioError(f"{what} did not happen in {seconds:g}s")
        time.sleep(2)


# ---------------------------------------------------------------- the movies


def read_movie(tmdb_id: int) -> dict[str, Any]:
    for movie in arr(RADARR, f"/movie?tmdbId={tmdb_id}") or []:
        if movie.get("tmdbId") == tmdb_id:
            return movie
    raise ScenarioError(f"Radarr does not hold TMDB id {tmdb_id}")


def make_video(target: Path) -> None:
    """A few seconds of moving test card: small, real, and no name of a source.

    Moving, because a still colour compresses to less than Bazarr looks at.
    """
    if target.is_file() and target.stat().st_size > SMALLEST_VIDEO:
        return
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        raise ScenarioError("ffmpeg is not installed: it makes the movies' files")
    target.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [
            ffmpeg, "-hide_banner", "-loglevel", "error", "-y",
            "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=24",
            "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo",
            "-t", "4", "-c:v", "libx264", "-preset", "ultrafast",
            "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest", str(target),
        ],
        check=True,
    )
    if target.stat().st_size <= SMALLEST_VIDEO:
        raise ScenarioError(f"{target.name} is smaller than Bazarr looks at")


def movies() -> None:
    for tmdb_id in MOVIES:
        movie = read_movie(tmdb_id)
        if movie.get("hasFile"):
            continue
        # Radarr's /media is the state's: the same folder, seen from here.
        folder = STATE_ROOT / str(movie["path"]).lstrip("/")
        make_video(folder / f"{folder.name}.mp4")
        arr(
            RADARR,
            "/command",
            "POST",
            {"name": "RescanMovie", "movieId": movie["id"]},
        )
        wait_for(
            f"Radarr taking {movie['title']}'s file",
            lambda tmdb_id=tmdb_id: read_movie(tmdb_id).get("hasFile"),
            90,
        )
        print(f"[testlab-seed] Radarr: {movie['title']} has a file")


# ---------------------------------------------------------------- the album


def album_row() -> dict[str, Any] | None:
    for row in arr(LIDARR, "/album") or []:
        if row.get("title") == ALBUM and (
            (row.get("artist") or {}).get("artistName") == ALBUM_ARTIST
        ):
            return row
    return None


def album_tracks() -> list[dict[str, Any]]:
    row = album_row()
    return arr(LIDARR, f"/track?albumId={row['id']}") or [] if row else []


def forged_tracks() -> list[Path]:
    return sorted(
        (STATE_ROOT / "downloads" / "spike").glob(
            f"{ALBUM_ARTIST} - {ALBUM} - *.flac"
        )
    )


def album() -> None:
    # The artist's page comes from MusicBrainz's mirror, a while after the add.
    tracks = wait_for(f"Lidarr naming {ALBUM}'s tracks", album_tracks, 240)
    if len(forged_tracks()) < len(tracks):
        testlab.run(
            testlab.compose_command(
                "run", "--build", "--rm", "testlab-forge", "--music-only",
                profiles=(*testlab.PROFILES, "forge"),
            ),
            capture=True,
            timeout=600,
        )
    print(f"[testlab-seed] forge: {len(forged_tracks())} tracks of {ALBUM}")


def album_filed() -> bool:
    """Whether Lidarr holds a file for every track of the album."""
    figures = (album_row() or {}).get("statistics") or {}
    total = int(figures.get("trackCount") or 0)
    return total > 0 and int(figures.get("trackFileCount") or 0) >= total


# ---------------------------------------------------------------- the history


def sonarr_history() -> int:
    return int(arr(SONARR, "/history?page=1&pageSize=1").get("totalRecords") or 0)


def history() -> None:
    """An episode imported by hand, then deleted: what Sonarr remembers of it.

    The library keeps no episode file, which is what every flow over it starts
    from. The two rows stay, and a history with nothing in it shows nothing.
    """
    if sonarr_history():
        return

    def scanned() -> dict[str, Any] | None:
        # The episodes come a while after the series, and the match with them.
        for item in arr(
            SONARR,
            "/manualimport?folder=/downloads/spike&filterExistingFiles=false",
        ):
            if EPISODE in str(item.get("path")) and item.get("episodes"):
                return item
        return None

    item = wait_for("Sonarr recognising the forged episode", scanned, 180)
    episode = int(item["episodes"][0]["id"])
    arr(
        SONARR,
        "/command",
        "POST",
        {
            "name": "ManualImport",
            "importMode": "copy",
            "files": [
                {
                    "path": item["path"],
                    "seriesId": item["series"]["id"],
                    "episodeIds": [episode],
                    "quality": item["quality"],
                    "languages": item["languages"],
                    "releaseGroup": item.get("releaseGroup") or "",
                }
            ],
        },
    )
    file_id = wait_for(
        "Sonarr importing the forged episode",
        lambda: arr(SONARR, f"/episode/{episode}").get("episodeFileId"),
        90,
    )
    arr(SONARR, f"/episodefile/{file_id}", "DELETE")
    # The empty folder would be one more series to the media servers.
    shutil.rmtree(
        STATE_ROOT / str(item["series"]["path"]).lstrip("/"), ignore_errors=True
    )
    print("[testlab-seed] Sonarr: an import and a deletion in the history")


# ---------------------------------------------------------------- Bazarr


def bazarr_total(path: str) -> int:
    return int((bazarr(f"{path}?start=0&length=1") or {}).get("total") or 0)


def filed_movies() -> int:
    return sum(1 for movie in arr(RADARR, "/movie") if movie.get("hasFile"))


def bazarr_reads_everything() -> bool:
    return bazarr_total("/movies") >= filed_movies() and bazarr_total(
        "/series"
    ) >= len(arr(SONARR, "/series"))


def connect_bazarr() -> None:
    """Bazarr's sources, its languages, and what a new title is given."""
    if not album_filed():
        # The media step has just put the tracks in Lidarr's folder.
        arr(LIDARR, "/command", "POST", {"name": "RescanFolders"})
        wait_for(f"Lidarr taking {ALBUM}'s files", album_filed, 180)
    # A list is the same key more than once, and an empty provider list is not
    # a list to Bazarr: hence pairs, not a map.
    form = [
        ("languages-enabled", "en"),
        ("languages-profiles", json.dumps([PROFILE])),
        ("settings-general-use_radarr", "true"),
        ("settings-radarr-ip", "radarr"),
        ("settings-radarr-port", "7878"),
        ("settings-radarr-apikey", "test-key"),
        ("settings-general-use_sonarr", "true"),
        ("settings-sonarr-ip", "sonarr"),
        ("settings-sonarr-port", "8989"),
        ("settings-sonarr-apikey", "test-key"),
        ("settings-general-movie_default_enabled", "true"),
        ("settings-general-movie_default_profile", "1"),
        ("settings-general-serie_default_enabled", "true"),
        ("settings-general-serie_default_profile", "1"),
        *(("settings-general-enabled_providers", name) for name in PROVIDERS),
    ]
    bazarr("/system/settings", "POST", form)
    for task in ("update_movies", "update_series"):
        bazarr("/system/tasks", "POST", [("taskid", task)])
    wait_for("Bazarr reading both libraries", bazarr_reads_everything, 240)
    print(
        f"[testlab-seed] Bazarr: {bazarr_total('/movies')} movies and "
        f"{bazarr_total('/series')} series"
    )


# ---------------------------------------------------------------- the check


def check() -> list[str]:
    """What is not there, in words; nothing when the libraries are whole."""
    missing = [
        f"{movie['title']} has no file"
        for movie in map(read_movie, MOVIES)
        if not movie.get("hasFile")
    ]
    if not sonarr_history():
        missing.append("Sonarr's history is empty")
    if not album_filed():
        missing.append(f"Lidarr does not hold every track of {ALBUM}")
    if not bazarr_reads_everything():
        missing.append("Bazarr does not read both libraries")
    elif not any(
        profile.get("name") == PROFILE["name"]
        for profile in bazarr("/system/languages/profiles") or []
    ):
        missing.append("Bazarr has no English profile")
    return missing


STEPS = {
    "movies": movies,
    "album": album,
    "history": history,
    "bazarr": connect_bazarr,
}


def main() -> int:
    parser = argparse.ArgumentParser(description="The libraries' files.")
    parser.add_argument("step", nargs="?", choices=sorted(STEPS))
    parser.add_argument("--check", action="store_true")
    arguments = parser.parse_args()
    if arguments.check == bool(arguments.step):
        parser.error("name one step, or pass --check")
    try:
        if arguments.check:
            missing = check()
            print("; ".join(missing) or "the libraries hold their files")
            return 1 if missing else 0
        STEPS[arguments.step]()
        return 0
    except (ScenarioError, testlab.LabError, subprocess.CalledProcessError) as error:
        print(f"library_files: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
