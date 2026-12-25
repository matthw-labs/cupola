#!/usr/bin/env python3
"""The house that keeps everything: what an app meets when nothing is ever deleted.

* Radarr: [MOVIES] movies in eight folders, two in three with a file;
* Sonarr: [SERIES] series and about 48,000 episodes, twenty thousand of them
  missing, one season of 1,150 episodes, one show with twenty-two years of daily
  ones, and shows whose next episodes have no date yet;
* qBittorrent: hundreds of torrents, which the two arrs read as a queue of
  hundreds of rows, season packs among them, and a few that cannot be imported;
* releases that wait on purpose, because the delay profile says so;
* names in fourteen languages and ten scripts, and the ones known to be trouble
  (`hoard_names.ODD`).

The services make their own database and their settings go through their API.
The library is written into the databases while they are down: a catalogue asked
for thousands of titles at every build would be rude, and it changes. Nothing
here exists outside this house, so no title can be refreshed from outside, and
the tasks that would try are put off for good.

Every movie and episode that has a file has one on the disk too, empty and of the
size it says it is, so a rescan finds what it expects.

    python3 test/e2e/testlab/testlab.py --house hoard build-house
    python3 test/e2e/testlab/hoard.py --check   # what the doctor runs
"""

from __future__ import annotations

import argparse
import hashlib
import http.cookiejar
import json
import random
import re
import secrets
import shutil
import sqlite3
import subprocess
import urllib.parse
import urllib.request
from collections import Counter
from collections.abc import Callable, Iterable
from contextlib import closing
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

import hoard_names as names
import library_files
import testlab
from scenarios.base import ScenarioError, request, require_ok
from small_house import SmallHouse, bencode, variable

HOUSE = SmallHouse("hoard")
ARRS = ("radarr", "sonarr")

MOVIES = 5000
#: The movies still to come out.
COMING = 50
SERIES = 800
#: Fifty pages of 250, where the app once stopped reading without a word.
LONG_LIST = 12_500

#: One season nobody ends, and a show that is on every weekday.
ENDLESS, ENDLESS_EPISODES = "終わらない航海", 1150
DAILY, DAILY_SEASONS, DAILY_EPISODES = "Tonight with Somebody", 22, 190
#: Shows whose next episodes are announced and have no date: Sonarr's `TBA`.
UNDATED = 24

#: The torrents the arrs asked for, by what is wrong with them.
PACKS = 40
ON_THEIR_WAY = {"radarr": 180, "sonarr": 150}
STUCK = 12
#: Of the stuck ones, those named like two titles of the library: the arr will
#: not choose between them.
TWINS = 3
SEEDING = 60
#: The releases a delay profile holds back.
DELAYED = 25
DELAY_MINUTES = 7 * 24 * 60

HISTORY = 12_000
BLOCKED = 1_500
POSTERS = 90
#: One title in this many has no poster, as happens.
NO_POSTER = 11

USER, PASSWORD = "admin", "cupola-pass"

NOW = datetime.now(timezone.utc).replace(microsecond=0)
#: Further than anybody will keep this lab.
NEVER = "2099-01-01 00:00:00Z"
#: The tasks that may run: the queue, and what the service says of itself.
TASKS = ("RefreshMonitoredDownloadsCommand", "MessagingCleanupCommand",
         "CheckHealthCommand")

FOLDERS = {
    "radarr": ("/media/movies", "/media/movies-4k", "/media/movies-old",
               "/media/movies-world", "/media/kids", "/media/documentaries",
               "/media/concerts", "/media/to sort (do not delete)"),
    "sonarr": ("/media/series", "/media/series-4k", "/media/anime", "/media/daily",
               "/media/series-old"),
}
PROFILES = ("Archive, whatever comes", "Remux only", "Small, for the train",
            "Old and rare: take it before it goes", "2160p HDR, never a rip",
            "Anime, two languages", "Kids", "Temporary (2021)")
#: The quality ids of the two arrs, which agree on these and on no others.
QUALITIES = {1: ("SDTV", 0.9), 5: ("720p.WEB-DL", 2.1), 6: ("720p.BluRay", 5),
             3: ("1080p.WEB-DL", 6), 7: ("1080p.BluRay", 14),
             18: ("2160p.WEB-DL", 19), 19: ("2160p.BluRay", 55)}
GROUPS = ("CUPOLA", "HOARD", "ATTIC", "SHELF")
GENRES = ("Action", "Animation", "Comedy", "Crime", "Documentary", "Drama",
          "Family", "Fantasy", "Horror", "Mystery", "Romance", "Thriller")

GB = 1_000_000_000


def at(moment: datetime) -> str:
    return moment.strftime("%Y-%m-%d %H:%M:%SZ")


def quality(number: int) -> str:
    return json.dumps(
        {"quality": number, "revision": {"version": 1, "real": 0, "isRepack": False}}
    )


def in_order(missing: list[Any], named: list[Any], all_named: list[Any],
             before: int) -> list[Any]:
    """[missing], with [TWINS] that share their name first among the stuck ones,
    which come after [before] others, and no other one among those."""
    times = Counter(all_named)
    # Of plain names: one with a sign in it is told by what the arr remembers.
    twins = [one for one, name in zip(missing, named) if times[name] > 1
             and re.fullmatch(r"The [A-Z][a-z]+ [A-Z][a-z]+", one[1])]
    alone = [one for one, name in zip(missing, named) if times[name] == 1]
    if len(twins) < TWINS:
        raise ScenarioError("too few titles share their name")
    return alone[:before] + twins[:TWINS] + alone[before:]


# ------------------------------------------------------------------ what is there


@dataclass
class File:
    path: str
    size: int


@dataclass
class Download:
    """A torrent, and what one of the arrs knows about it."""

    name: str
    size: int
    category: str
    #: The rows the arr ties it to: a movie, or a series and its episodes.
    title: int = 0
    episodes: tuple[int, ...] = ()
    #: Whether its content is here, and whether it is left stopped.
    there: bool = False
    stopped: bool = False
    torrent: bytes = b""
    hash: str = ""


@dataclass
class Shelves:
    files: list[File] = field(default_factory=list)
    downloads: list[Download] = field(default_factory=list)
    posters: dict[str, list[int]] = field(default_factory=dict)


def file_of(
    draw: random.Random, folder: str, title: str, mark: str, share: float = 1
) -> tuple[File, int, str, str]:
    """A file with its quality, its release's name and its group.

    [mark] is the year or the episode: a long title is cut, and it never is.
    """
    number = draw.choice(list(QUALITIES))
    words, size = QUALITIES[number]
    group = draw.choice(GROUPS)
    release = names.release(title, f"{mark}.{words}.x265-{group}")
    size = int(size * share * draw.uniform(0.6, 1.5) * GB)
    return File(f"{folder}/{release}.mkv", size), number, release, group


def media_info(service: str, draw: random.Random, number: int, runtime: int) -> str:
    wide = {1: 720, 5: 1280, 6: 1280, 18: 3840, 19: 3840}.get(number, 1920)
    tongues = draw.sample(["eng", "ita", "jpn", "fra", "deu", "spa"], draw.randint(1, 4))
    # Radarr lists the streams of a file, Sonarr only their languages, and each
    # fails to answer for a file that is written the other's way.
    sound = {
        "radarr": {
            "audioStreams": [
                {"language": tongue, "format": "eac3", "codecId": "", "profile": "",
                 "bitrate": 640_000, "channels": 6, "channelPositions": "5.1(side)"}
                for tongue in tongues
            ],
            "subtitleStreams": [{"language": tongue, "format": "subrip"}
                                for tongue in tongues],
        },
        "sonarr": {
            "audioFormat": "eac3", "audioBitrate": 640_000,
            "audioStreamCount": len(tongues), "audioChannels": 6,
            "audioChannelPositions": "5.1(side)",
            "audioLanguages": tongues, "subtitles": tongues,
        },
    }[service]
    return json.dumps(
        {
            "schemaRevision": 16,
            "containerFormat": "matroska,webm",
            "videoFormat": "hevc",
            "videoCodecID": "x265",
            "videoProfile": "Main 10",
            "videoBitrate": 0,
            "videoBitDepth": 10,
            "videoMultiViewCount": 1,
            "videoHdrFormat": "hdr10" if wide == 3840 else "none",
            "height": wide * 9 // 16,
            "width": wide,
            "runTime": str(timedelta(minutes=max(runtime, 1))),
            "videoFps": 23.976,
            **sound,
            "scanType": "Progressive",
        }
    )


def overview(draw: random.Random, title: str) -> str:
    said = (
        f"Nobody in the valley speaks of {title} any more.",
        "A letter arrives forty years late, and it is addressed to the wrong house.",
        "Two brothers inherit a cinema, and the debts that kept it open.",
        "What was meant to last a weekend goes on for a winter.",
        "She came back to sell the land. The land had other plans.",
    )
    lines = draw.choice((0, 1, 2, 2, 3, 5, 24))
    return " ".join(draw.choice(said) for _ in range(lines))


class Library:
    """One arr's database, open while the arr is down."""

    def __init__(self, service: str, shelves: Shelves) -> None:
        self.service = service
        self.shelves = shelves
        self.draw = random.Random(f"{service} of the hoard")
        path = HOUSE.state / service / f"{service}.db"
        self.db = sqlite3.connect(path)
        self.profiles = [row[0] for row in self.db.execute("SELECT Id FROM QualityProfiles")]
        self.tags = [row[0] for row in self.db.execute("SELECT Id FROM Tags")]

    def rows(self, table: str, rows: Iterable[dict[str, Any]]) -> None:
        rows = list(rows)
        columns = ", ".join(f'"{name}"' for name in rows[0])
        values = ", ".join(f":{name}" for name in rows[0])
        self.db.executemany(f'INSERT INTO "{table}" ({columns}) VALUES ({values})', rows)

    def images(self, number: int) -> str:
        if number % NO_POSTER:
            self.shelves.posters.setdefault(self.service, []).append(number)
        return json.dumps([{"coverType": "poster"}])

    def some_tags(self) -> str:
        return json.dumps(self.draw.sample(self.tags, self.draw.choice((0, 0, 1, 1, 3))))

    def indexers(self) -> None:
        """Thirty places to ask, none of which is there."""
        self.rows(
            "Indexers",
            (
                {
                    "Name": f"Tracker {number:02} (Prowlarr)",
                    "Implementation": "Torznab",
                    "Settings": json.dumps(
                        {"minimumSeeders": 1, "seedCriteria": {},
                         "baseUrl": f"http://127.0.0.1:9/{number}/", "apiPath": "/api",
                         "apiKey": "test-key", "categories": [2000, 5000],
                         "multiLanguages": [], "failDownloads": []}
                    ),
                    "ConfigContract": "TorznabSettings",
                    "EnableRss": 1,
                    "EnableAutomaticSearch": 1,
                    "EnableInteractiveSearch": 1,
                    "Priority": 25,
                    "Tags": "[]",
                }
                for number in range(1, 31)
            ),
        )

    def grabbed(self, download: Download, number: int) -> dict[str, Any]:
        """What the arr remembers of a download it asked for."""
        return {
            "SourceTitle": download.name,
            "Date": at(NOW - timedelta(hours=self.draw.randint(2, 900))),
            "Quality": quality(number),
            "Data": json.dumps(
                {"indexer": "Tracker 07 (Prowlarr)", "nzbInfoUrl": None,
                 "releaseGroup": "HOARD", "downloadClient": "qBittorrent",
                 "downloadClientName": "qBittorrent", "size": str(download.size),
                 "guid": download.hash, "protocol": "2", "indexerFlags": "0",
                 "releaseSource": "Rss", "torrentInfoHash": download.hash}
            ),
            "EventType": 1,
            "DownloadId": download.hash.upper(),
            "Languages": "[1]",
        }

    def held_back(self, name: str, size: int) -> dict[str, Any]:
        """A release the delay profile says to wait for."""
        since = NOW - timedelta(hours=self.draw.randint(1, 40))
        return {
            "Title": name,
            "Added": at(since),
            "Release": json.dumps(
                {"guid": hashlib.sha1(name.encode()).hexdigest(), "title": name,
                 "size": size, "downloadUrl": "http://127.0.0.1:9/7/download",
                 "infoUrl": "", "indexerId": 7, "indexer": "Tracker 07 (Prowlarr)",
                 "indexerPriority": 25, "downloadProtocol": "torrent",
                 "publishDate": since.isoformat().replace("+00:00", "Z")}
            ),
            "Reason": 0,
        }

    def close(self) -> None:
        self.db.execute(
            "UPDATE ScheduledTasks SET LastExecution = ? WHERE "
            + " AND ".join(f"TypeName NOT LIKE '%.{task}'" for task in TASKS),
            (NEVER,),
        )
        self.db.commit()
        self.db.close()


# --------------------------------------------------------------------- the movies


def fill_radarr(shelves: Shelves) -> None:
    library = Library("radarr", shelves)
    draw = library.draw
    metadata, movies, files, missing = [], [], [], []
    for number, (title, language) in zip(range(1, MOVIES + 1), names.titles(1)):
        year = draw.choice((*range(1921, 2027), *range(1995, 2027)))
        # Three in a hundred are announced, and nothing is known of them yet.
        unknown = draw.random() < 0.03
        out = datetime(year, draw.randint(1, 12), draw.randint(1, 28), tzinfo=timezone.utc)
        out = min(out, NOW - timedelta(days=200))
        # A few come out in the year after the house was built, one a week.
        coming = not unknown and number % (MOVIES // COMING) == 0
        if coming:
            out = NOW + timedelta(days=7 * (number * COMING // MOVIES) - 3)
            year = out.year
        runtime = 0 if unknown else draw.randint(4, 240)
        folder = f"{draw.choice(FOLDERS['radarr'])}/{names.in_a_path(title)} ({year}) {number}"
        metadata.append(
            {
                "Id": number,
                "TmdbId": 8_000_000 + number,
                "ImdbId": None if unknown else f"tt9{number:07}",
                "Images": library.images(number),
                "Genres": json.dumps(draw.sample(GENRES, draw.randint(0, 4))),
                "Title": title,
                "SortTitle": names.sorted_as(title),
                "CleanTitle": names.clean(title),
                "OriginalTitle": title,
                "CleanOriginalTitle": names.clean(title),
                "OriginalLanguage": language,
                "Status": 0 if unknown else 1 if coming else 3,
                "LastInfoSync": at(NOW),
                "Runtime": runtime,
                "InCinemas": None if unknown else at(out),
                "PhysicalRelease": None if unknown else at(out + timedelta(days=120)),
                "Year": 0 if unknown else year,
                "Ratings": "{}" if unknown else json.dumps(
                    {"tmdb": {"votes": draw.randint(0, 9000),
                              "value": round(draw.uniform(2, 9), 1), "type": "user"}}
                ),
                "Recommendations": "[]",
                "Studio": draw.choice(("", "Attic Pictures", "松竹梅フィルム")),
                "Overview": overview(draw, title),
                "Popularity": round(draw.uniform(0, 40), 2),
                "Keywords": "[]",
            }
        )
        held = not unknown and not coming and draw.random() < 0.68
        if held:
            file, kind, release, group = file_of(draw, folder, title, str(year))
            shelves.files.append(file)
            files.append(
                {
                    "Id": number,
                    "MovieId": number,
                    "Quality": quality(kind),
                    "Size": file.size,
                    "DateAdded": at(NOW - timedelta(days=draw.randint(0, 2500))),
                    "SceneName": release,
                    "MediaInfo": media_info("radarr", draw, kind, runtime),
                    "ReleaseGroup": group,
                    "RelativePath": file.path.removeprefix(f"{folder}/"),
                    "Languages": json.dumps([language]),
                    "IndexerFlags": 0,
                }
            )
        monitored = draw.random() < 0.8
        if monitored and not held and not unknown and not coming:
            missing.append((number, title, year))
        movies.append(
            {
                "Id": number,
                "Path": folder,
                "Monitored": int(monitored),
                "QualityProfileId": draw.choice(library.profiles),
                "Added": at(NOW - timedelta(days=draw.randint(0, 2500))),
                "Tags": library.some_tags(),
                "MovieFileId": number if held else 0,
                "MinimumAvailability": 3,
                "MovieMetadataId": number,
            }
        )
    library.rows("MovieMetadata", metadata)
    library.rows("Movies", movies)
    library.rows("MovieFiles", files)
    library.indexers()

    wanted = iter(in_order(missing, [(title, year) for _, title, year in missing],
                           [(row["Title"], row["Year"]) for row in metadata],
                           ON_THEIR_WAY["radarr"]))
    asked = []
    for index in range(ON_THEIR_WAY["radarr"] + STUCK):
        number, title, year = next(wanted)
        kind = draw.choice((3, 7, 18, 19))
        words, size = QUALITIES[kind]
        # The last ones are complete, and are not what they say they are.
        stuck = index >= ON_THEIR_WAY["radarr"]
        download = Download(
            name=names.release(title, f"{year}.{words}.x265-HOARD"),
            size=200_000 if stuck else int(size * GB),
            category="radarr",
            title=number,
            there=stuck,
            stopped=not stuck and index % 5 == 0,
        )
        sign(download)
        shelves.downloads.append(download)
        asked.append({**library.grabbed(download, kind), "MovieId": number})
    library.rows("History", asked)
    library.rows(
        "PendingReleases",
        (
            {
                **library.held_back(
                    release := names.release(title, f"{year}.2160p.WEB-DL.x265-ATTIC"),
                    19 * GB,
                ),
                "MovieId": number,
                "ParsedMovieInfo": json.dumps(
                    {"movieTitles": [title], "originalTitle": release,
                     "releaseTitle": release, "simpleReleaseTitle": release,
                     "quality": json.loads(quality(18)), "languages": [1],
                     "releaseGroup": "ATTIC", "year": year, "tmdbId": 0}
                ),
            }
            for number, title, year in (next(wanted) for _ in range(DELAYED))
        ),
    )
    held = [(row["MovieId"], row["SceneName"], row["Quality"]) for row in files]
    library.rows(
        "History",
        (
            {
                "SourceTitle": release,
                "Date": at(NOW - timedelta(minutes=draw.randint(60, 3_000_000))),
                "Quality": kind,
                "Data": json.dumps({"downloadClient": "qBittorrent",
                                    "downloadClientName": "qBittorrent"}),
                "EventType": draw.choice((1, 3, 3, 4, 6)),
                "MovieId": number,
                "Languages": "[1]",
            }
            for number, release, kind in draw.choices(held, k=HISTORY)
        ),
    )
    library.rows(
        "Blocklist",
        (
            {
                "SourceTitle": release,
                "Quality": kind,
                "Date": at(NOW - timedelta(minutes=draw.randint(60, 2_000_000))),
                "Size": 9 * GB,
                "Protocol": 2,
                "Indexer": "Tracker 07 (Prowlarr)",
                "Message": "Download failed: the archive is damaged",
                "MovieId": number,
                "Languages": "[1]",
                "IndexerFlags": 0,
            }
            for number, release, kind in draw.choices(held, k=BLOCKED)
        ),
    )
    library.close()


# --------------------------------------------------------------------- the series


@dataclass
class Show:
    title: str
    language: int
    #: 0 with seasons, 1 by date, 2 counted from the first.
    kind: int
    seasons: list[int]
    #: Episodes to come: how many have a date, and how many have none.
    dated: int = 0
    undated: int = 0


def shows(draw: random.Random) -> Iterable[Show]:
    yield Show(ENDLESS, 8, 2, [ENDLESS_EPISODES], dated=40)
    yield Show(DAILY, 1, 1, [DAILY_EPISODES] * DAILY_SEASONS, dated=200)
    for number, (title, language) in zip(range(SERIES - 2), names.titles(2)):
        # The undated ones are among the names a test can ask for by itself.
        waits = len(names.ODD) <= number < len(names.ODD) + UNDATED
        kind = 2 if language == 8 else 0
        seasons = [draw.randint(6, 22) for _ in range(draw.choice((1, 1, 2, 3, 4, 6, 9)))]
        yield Show(
            title,
            language,
            kind,
            seasons,
            dated=9 if waits or draw.random() < 0.2 else 0,
            undated=5 if waits else 0,
        )


def fill_sonarr(shelves: Shelves) -> None:
    library = Library("sonarr", shelves)
    draw = library.draw
    series, episodes, files, missing, packs = [], [], [], [], []
    for number, show in enumerate(shows(draw), 1):
        title, count = show.title, len(show.seasons)
        folder = f"{draw.choice(FOLDERS['sonarr'])}/{names.in_a_path(title)} {number}"
        going = bool(show.dated or show.undated)
        aired = sum(show.seasons)
        # The last one that aired was this week, or years ago.
        step = timedelta(days=1 if show.kind == 1 else 7)
        last = NOW - timedelta(days=draw.randint(0, 6) if going else draw.randint(300, 9000))
        day = last - step * (aired - 1)
        first = day
        # Some shelves are full, some were begun and left.
        full = draw.choice((0, 0.2, 0.5, 0.6, 0.8, 0.95))
        monitored = draw.random() < 0.85
        absolute = 0
        for season, length in enumerate(show.seasons, 1):
            is_last = season == count
            absent = []
            coming = show.dated + show.undated if is_last else 0
            for episode in range(1, length + coming + 1):
                absolute += 1
                key = len(episodes) + 1
                has_aired = episode <= length
                dated = episode <= length + (show.dated if is_last else 0)
                held = has_aired and draw.random() < full
                if held:
                    file, kind, release, group = file_of(
                        draw, f"{folder}/Season {season:02}", title,
                        f"S{season:02}E{episode:02}", share=0.2,
                    )
                    shelves.files.append(file)
                    files.append(
                        {
                            "Id": key,
                            "SeriesId": number,
                            "Quality": quality(kind),
                            "Size": file.size,
                            "DateAdded": at(NOW - timedelta(days=draw.randint(0, 2500))),
                            "SeasonNumber": season,
                            "SceneName": release,
                            "ReleaseGroup": group,
                            "MediaInfo": media_info("sonarr", draw, kind, 42),
                            "RelativePath": file.path.removeprefix(f"{folder}/"),
                            "Languages": json.dumps([show.language]),
                        }
                    )
                elif has_aired and monitored:
                    absent.append(key)
                episodes.append(
                    {
                        "Id": key,
                        "SeriesId": number,
                        "SeasonNumber": season,
                        "EpisodeNumber": episode,
                        "Title": f"Part {absolute}" if dated else "TBA",
                        "Overview": overview(draw, title) if has_aired else None,
                        "EpisodeFileId": key if held else 0,
                        "AbsoluteEpisodeNumber": absolute if show.kind == 2 else None,
                        "Monitored": 1,
                        "AirDateUtc": at(day) if dated else None,
                        "AirDate": day.strftime("%Y-%m-%d") if dated else None,
                        "Ratings": '{"votes": 0, "value": 0}',
                        "Images": "[]",
                        "UnverifiedSceneNumbering": 0,
                        "TvdbId": 7_000_000 + key,
                        "Runtime": 42,
                    }
                )
                day += step
            if len(absent) == length and show.kind == 0:
                packs.append((number, title, f"S{season:02}", tuple(absent)))
            else:
                missing += [(number, title, season, key) for key in absent[:2]]
        series.append(
            {
                "Id": number,
                "TvdbId": 9_000_000 + number,
                "TvRageId": 0,
                "Title": title,
                "TitleSlug": f"hoard-{number}",
                "CleanTitle": names.clean(title),
                "Status": 0 if going else 1,
                "Overview": overview(draw, title),
                "Images": library.images(number),
                "Path": folder,
                "Monitored": int(monitored),
                "SeasonFolder": 1,
                "LastInfoSync": at(NOW),
                "Runtime": 42,
                "SeriesType": show.kind,
                "Network": draw.choice(("", "Attic TV", "テレビ屋根裏")),
                "UseSceneNumbering": 0,
                "FirstAired": at(first),
                "Year": first.year,
                "Seasons": json.dumps(
                    [{"seasonNumber": season, "monitored": True, "images": []}
                     for season in range(1, count + 1)]
                ),
                "Actors": "[]",
                "Ratings": json.dumps({"votes": draw.randint(0, 9000),
                                       "value": round(draw.uniform(2, 9), 1)}),
                "Genres": json.dumps(draw.sample(GENRES, draw.randint(0, 4))),
                "SortTitle": names.sorted_as(title),
                "QualityProfileId": draw.choice(library.profiles),
                "Tags": library.some_tags(),
                "Added": at(NOW - timedelta(days=draw.randint(0, 2500))),
                "TvMazeId": 0,
                "OriginalLanguage": show.language,
                "LastAired": at(last),
            }
        )
    library.rows("Series", series)
    library.rows("Episodes", episodes)
    library.rows("EpisodeFiles", files)
    library.indexers()

    asked = []
    for index, (number, title, mark, keys) in enumerate(draw.sample(packs, PACKS)):
        asked += ask_for(library, shelves, index, number, title, mark, keys)
    draw.shuffle(missing)
    singles = in_order(missing, [title for _, title, _, _ in missing],
                       [row["Title"] for row in series], ON_THEIR_WAY["sonarr"])
    singles = singles[: ON_THEIR_WAY["sonarr"] + STUCK + DELAYED]
    numbers = {row["Id"]: row["EpisodeNumber"] for row in episodes}
    for index, (number, title, season, key) in enumerate(singles[:-DELAYED]):
        mark = f"S{season:02}E{numbers[key]:02}"
        stuck = index >= ON_THEIR_WAY["sonarr"]
        asked += ask_for(library, shelves, index, number, title, mark, (key,), stuck)
    library.rows("History", asked)
    pending = []
    for number, title, season, key in singles[-DELAYED:]:
        release = names.release(
            title, f"S{season:02}E{numbers[key]:02}.2160p.WEB-DL.x265-ATTIC"
        )
        pending.append(
            {
                **library.held_back(release, 4 * GB),
                "SeriesId": number,
                "ParsedEpisodeInfo": json.dumps(
                    {"releaseTitle": release, "seriesTitle": title,
                     "seriesTitleInfo": {"title": title, "titleWithoutYear": title,
                                         "year": 0},
                     "quality": json.loads(quality(18)), "seasonNumber": season,
                     "episodeNumbers": [numbers[key]], "absoluteEpisodeNumbers": [],
                     "specialAbsoluteEpisodeNumbers": [], "languages": [1],
                     "fullSeason": False, "releaseGroup": "ATTIC"}
                ),
            }
        )
    library.rows("PendingReleases", pending)
    held = [(row["SeriesId"], row["Id"], row["SceneName"], row["Quality"]) for row in files]
    library.rows(
        "History",
        (
            {
                "EpisodeId": key,
                "SeriesId": number,
                "SourceTitle": release,
                "Date": at(NOW - timedelta(minutes=draw.randint(60, 3_000_000))),
                "Quality": kind,
                "Data": json.dumps({"downloadClient": "qBittorrent",
                                    "downloadClientName": "qBittorrent"}),
                "EventType": draw.choice((1, 3, 3, 4, 5)),
                "Languages": "[1]",
            }
            for number, key, release, kind in draw.choices(held, k=HISTORY)
        ),
    )
    library.close()


def ask_for(
    library: Library,
    shelves: Shelves,
    index: int,
    number: int,
    title: str,
    mark: str,
    keys: tuple[int, ...],
    stuck: bool = False,
) -> list[dict[str, Any]]:
    download = Download(
        name=names.release(title, f"{mark}.1080p.WEB-DL.x265-HOARD"),
        size=200_000 if stuck else 2 * GB * len(keys),
        category="sonarr",
        title=number,
        episodes=keys,
        there=stuck,
        stopped=not stuck and index % 5 == 0,
    )
    sign(download)
    shelves.downloads.append(download)
    row = library.grabbed(download, 3)
    return [{**row, "SeriesId": number, "EpisodeId": key} for key in keys]


# ------------------------------------------------------------------- qBittorrent


def content(download: Download) -> bytes:
    """Bytes that are always the same, and are no video."""
    return (download.name.encode() * (download.size // len(download.name.encode()) + 1))[
        : download.size
    ]


def sign(download: Download) -> None:
    """Make the torrent, and know its hash before anybody is given it."""
    piece = 16 * 1024 * 1024 if download.size > GB else 16 * 1024
    if download.there:
        held = content(download)
        pieces = b"".join(
            hashlib.sha1(held[start : start + piece]).digest()
            for start in range(0, len(held), piece)
        )
    else:
        # Pieces nobody has: this one will be waited for, for ever.
        count = -(-download.size // piece)
        pieces = random.Random(download.name).randbytes(20 * count)
    # Two shows can share their name, and then their releases do: it is where
    # they come from that makes them two torrents.
    info = {"length": download.size, "name": f"{download.name}.mkv",
            "piece length": piece, "pieces": pieces, "private": 1,
            "source": f"{download.category} {download.title}"}
    download.torrent = bencode({"info": info})
    download.hash = hashlib.sha1(bencode(info)).hexdigest()


def seeding() -> list[Download]:
    """What was finished long ago, and stays for the ratio."""
    made = []
    for index, (title, _) in zip(range(SEEDING), names.titles(3)):
        made.append(
            Download(
                name=names.release(title, f"{1960 + index}.720p.BluRay.x264-SHELF"),
                size=40_000 + index,
                category="kept",
                there=True,
            )
        )
        sign(made[-1])
    return made


class Client:
    def __init__(self) -> None:
        self.address = HOUSE.address("qbittorrent")
        jar = http.cookiejar.CookieJar()
        self.opener = urllib.request.build_opener(
            urllib.request.HTTPCookieProcessor(jar)
        )
        self.post("auth/login", {"username": USER, "password": PASSWORD})

    def _send(self, path: str, **how: Any) -> Any:
        status, body = request(
            f"{self.address}/api/v2/{path}", opener=self.opener, timeout=120, **how
        )
        if status == 204:
            return ""
        require_ok(status, body, f"qBittorrent's {path}")
        return body

    def post(self, path: str, form: dict[str, str]) -> Any:
        kind = {"Content-Type": "application/x-www-form-urlencoded"}
        body = urllib.parse.urlencode(form).encode()
        return self._send(path, method="POST", payload=body, headers=kind)

    def add(self, downloads: list[Download], category: str, stopped: bool) -> None:
        boundary = secrets.token_hex(16)
        fields = {"savepath": "/downloads", "category": category,
                  "stopped": str(stopped).lower()}
        parts = [
            f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"'
            f"\r\n\r\n{value}\r\n".encode()
            for name, value in fields.items()
        ]
        for index, download in enumerate(downloads):
            parts.append(
                f'--{boundary}\r\nContent-Disposition: form-data; name="torrents"; '
                f'filename="{index}.torrent"\r\n'
                "Content-Type: application/x-bittorrent\r\n\r\n".encode()
                + download.torrent
                + b"\r\n"
            )
        parts.append(f"--{boundary}--\r\n".encode())
        self._send(
            "torrents/add",
            method="POST",
            payload=b"".join(parts),
            headers={"Content-Type": f"multipart/form-data; boundary={boundary}"},
        )

    def torrents(self) -> list[dict[str, Any]]:
        return self._send("torrents/info")


def make_torrents(downloads: list[Download]) -> None:
    folder = HOUSE.state / "downloads"
    folder.mkdir(parents=True, exist_ok=True)
    for download in downloads:
        if download.there:
            (folder / f"{download.name}.mkv").write_bytes(content(download))
    client = Client()
    # The arrs make their own as soon as they are given a client.
    client.post("torrents/createCategory", {"category": "kept", "savePath": ""})
    for category in ("radarr", "sonarr", "kept"):
        for stopped in (False, True):
            some = [one for one in downloads
                    if one.category == category and one.stopped == stopped]
            for start in range(0, len(some), 50):
                client.add(some[start : start + 50], category, stopped)
    wait_for(
        "qBittorrent taking every torrent",
        lambda: len(client.torrents()) == len(downloads),
    )


# ------------------------------------------------------------------ the two arrs


def wait_for(what: str, probe: Callable[[], Any], seconds: float = 120) -> Any:
    return library_files.wait_for(what, probe, seconds)


def arr(service: str, path: str, what: str, payload: Any = None, method: str = "") -> Any:
    status, body = request(
        f"{HOUSE.address(service)}/api/v3{path}",
        method=method or ("GET" if payload is None else "POST"),
        payload=payload,
        headers={"X-Api-Key": HOUSE.key_of(service)},
        timeout=120,
    )
    require_ok(status, body, what)
    return body


def set_up(service: str) -> None:
    """Everything the arr has an API for: folders, client, profiles, tags, delay."""
    for folder in FOLDERS[service]:
        (HOUSE.state / folder.lstrip("/")).mkdir(parents=True, exist_ok=True)
        arr(service, "/rootfolder", f"{service}'s {folder}", {"path": folder})
    schema = arr(service, "/downloadclient/schema", f"{service}'s clients")
    form = next(item for item in schema if item["implementation"] == "QBittorrent")
    values = {"host": "127.0.0.1", "port": HOUSE.house.services["qbittorrent"],
              "username": USER, "password": PASSWORD,
              "movieCategory": service, "tvCategory": service}
    for each in form["fields"]:
        if each["name"] in values:
            each["value"] = values[each["name"]]
    arr(service, "/downloadclient", f"{service}'s client",
        {**form, "name": "qBittorrent", "enable": True})
    first = arr(service, "/qualityprofile", f"{service}'s profiles")[0]
    first.pop("id")
    for name in PROFILES:
        arr(service, "/qualityprofile", f"the profile {name}", {**first, "name": name})
    for number in range(1, 41):
        arr(service, "/tag", "a tag", {"label": f"shelf-{number:02}"})
    delay = arr(service, "/delayprofile", f"{service}'s delay")[0]
    arr(service, f"/delayprofile/{delay['id']}", f"{service}'s delay",
        {**delay, "torrentDelay": DELAY_MINUTES, "usenetDelay": DELAY_MINUTES},
        method="PUT")


def make_files(shelves: Shelves) -> None:
    """An empty file of the right size for everything the arrs say they have."""
    seen: set[Path] = set()
    for file in shelves.files:
        path = HOUSE.state / file.path.lstrip("/")
        if path.parent not in seen:
            path.parent.mkdir(parents=True, exist_ok=True)
            seen.add(path.parent)
        with path.open("wb") as handle:
            handle.truncate(file.size)


def make_posters(shelves: Shelves) -> None:
    made = HOUSE.state / "posters"
    made.mkdir(exist_ok=True)
    drawn = subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i",
         f"gradients=s=300x450:rate=1:duration={POSTERS}:seed=7,hue=h=t*{360 // POSTERS}",
         "-frames:v", str(POSTERS), "-q:v", "6", str(made / "%d.jpg")],
        capture_output=True,
        text=True,
    )
    if drawn.returncode != 0:
        raise ScenarioError(f"the posters: {drawn.stderr.strip()[-300:]}")
    for service, numbers in shelves.posters.items():
        for number in numbers:
            folder = HOUSE.state / service / "MediaCover" / str(number)
            folder.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(made / f"{number % POSTERS + 1}.jpg", folder / "poster.jpg")
    shutil.rmtree(made)


# -------------------------------------------------------------- the whole house


def make() -> None:
    keys = HOUSE.wait_for_keys(ARRS)
    for service in ARRS:
        set_up(service)
    print("[testlab] hoard: the arrs are set up")
    testlab.run(testlab.compose_command("stop", *ARRS), capture=True, timeout=120)
    shelves = Shelves()
    fill_radarr(shelves)
    fill_sonarr(shelves)
    shelves.downloads += seeding()
    print(f"[testlab] hoard: {len(shelves.files)} files to make")
    make_files(shelves)
    make_posters(shelves)
    make_torrents(shelves.downloads)
    print(f"[testlab] hoard: {len(shelves.downloads)} torrents")
    testlab.compose_up()
    HOUSE.write_down(
        {
            **{variable(name): key for name, key in keys.items()},
            "CUPOLA_TESTLAB_QBITTORRENT_USERNAME": USER,
            "CUPOLA_TESTLAB_QBITTORRENT_PASSWORD": PASSWORD,
        }
    )
    wait_for("the two queues", lambda: all(queue(name) for name in ARRS))


def queue(service: str) -> int:
    return int(arr(service, "/queue?pageSize=1", f"{service}'s queue")["totalRecords"])


def rows_of(service: str, status: str) -> list[dict[str, Any]]:
    # The ones it ties to no title are left out unless they are asked for.
    unknown = {"radarr": "includeUnknownMovieItems",
               "sonarr": "includeUnknownSeriesItems"}[service]
    page = arr(service, f"/queue?pageSize=2000&{unknown}=true", f"{service}'s queue")
    return [row for row in page["records"] if row["status"] == status]


def check() -> list[str]:
    """What is not as this house should be, in words."""
    wrong: list[str] = []

    def expect(what: str, seen: Any, wanted: bool) -> None:
        if not wanted:
            wrong.append(f"{what}: {seen}")

    # The queue is read again every minute, and the first time after a start.
    wait_for("the queue of the season packs",
             lambda: queue("sonarr") >= PACKS * 6 + ON_THEIR_WAY["sonarr"])
    wait_for("the queue of the movies",
             lambda: queue("radarr") >= ON_THEIR_WAY["radarr"] + DELAYED)
    movies = arr("radarr", "/movie", "the movies")
    expect("movies in Radarr", len(movies), len(movies) == MOVIES)
    titles = {movie["title"] for movie in movies}
    lost = [title for title in names.ODD if title not in titles]
    expect("names Radarr lost", lost, not lost)
    series = arr("sonarr", "/series", "the series")
    expect("series in Sonarr", len(series), len(series) == SERIES)
    absent = arr("sonarr", "/wanted/missing?pageSize=1", "the missing")["totalRecords"]
    expect("episodes missing, for a list that is long", absent, absent > LONG_LIST)
    for service in ARRS:
        wait_for(f"what {service} cannot import",
                 lambda: len(rows_of(service, "completed")) >= STUCK, 180)
        delayed = len(rows_of(service, "delay"))
        expect(f"releases {service} holds back", delayed, delayed == DELAYED)
        stuck = rows_of(service, "completed")
        expect(f"downloads {service} cannot import", len(stuck), len(stuck) == STUCK)
        twins = [row for row in stuck if row["trackedDownloadState"] == "downloading"]
        expect(f"downloads {service} finds two titles for", len(twins),
               len(twins) == TWINS)
    torrents = len(Client().torrents())
    asked = sum(ON_THEIR_WAY.values()) + PACKS + 2 * STUCK + SEEDING
    expect("torrents", torrents, torrents == asked)
    with closing(sqlite3.connect(
        f"file:{HOUSE.state / 'sonarr' / 'sonarr.db'}?mode=ro", uri=True)) as db:
        undated = db.execute(
            "SELECT COUNT(*) FROM Episodes WHERE AirDateUtc IS NULL").fetchone()[0]
    expect("episodes with no date", undated, undated == UNDATED * 5)
    # What a screen asks for with everything in it: a file the arr cannot read
    # fails the whole answer.
    first, last = (f"{NOW + timedelta(days=days):%Y-%m-%d}" for days in (-30, 60))
    for service, embeds in {"radarr": "", "sonarr": "&includeEpisodeFile=true"}.items():
        coming = arr(service, f"/calendar?start={first}&end={last}{embeds}",
                     f"{service}'s calendar")
        expect(f"what {service} has coming", len(coming), bool(coming))
    known = HOUSE.written()
    wrong += [f"{name}'s key is not the one written down" for name in ARRS
              if known.get(variable(name)) != HOUSE.key_of(name)]
    return wrong


def main() -> int:
    parser = argparse.ArgumentParser(description="The house that keeps everything.")
    parser.add_argument("--check", action="store_true")
    if parser.parse_args().check:
        wrong = check()
        print("; ".join(wrong) or f"{MOVIES} movies, {SERIES} series, and their queues")
        return 1 if wrong else 0
    make()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
