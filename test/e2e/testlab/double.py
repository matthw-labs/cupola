#!/usr/bin/env python3
"""The house with two of each: what an app must never take one for the other.

* Radarr for the television and Radarr for the projector, Sonarr for the series
  and Sonarr for the anime. Each pair is two real servers that number their rows
  from 1, so the same number is another title on the other one (movie 1 is Fight
  Club here and Dune there), and so are its profile, its folder and its tag;
* some titles are in both, each time in another state: here with a file and there
  coming down, or missing here and on the disk there;
* one SABnzbd for the four of them, told apart by its categories, with a job in
  each state: one coming down slowly, some waiting behind it, one paused, one
  imported, two that finished and cannot be imported, two that failed;
* an indexer all four search (`double_feed.py`), so a release can be looked for
  and taken on either side;
* Plex with a library for each folder: a movie that is in both is two items, and
  so is a show. The anime is on a metadata provider of its own.

Nobody signed in to that Plex. It answers the private networks, takes any token,
and is told which title is which by the lab's own catalogues.

    python3 test/e2e/testlab/testlab.py --house double build-house
    python3 test/e2e/testlab/double.py --check   # what the doctor runs
"""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import urllib.parse
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import double_feed
import library_files
import nntp_server
from scenarios.base import ScenarioError, request, require_ok
from seed_lab import PLEX_HOUSE
from small_house import SmallHouse, variable

HOUSE = SmallHouse("double")
SAB_KEY = "test-key"  # the one its tracked settings carry
GB = 1_000_000_000


@dataclass(frozen=True)
class Movie:
    tmdb: int
    title: str
    there: bool = False
    monitored: bool = True


@dataclass(frozen=True)
class Show:
    tvdb: int
    title: str
    kind: str = "standard"
    #: What Sonarr is told to follow as it is added.
    monitor: str = "all"
    #: The episodes of its first season that have a file.
    there: int = 0


@dataclass(frozen=True)
class Server:
    """One of the four arrs, and what makes it another than its twin."""

    folder: str
    category: str
    profile: str
    #: The profile of the service it is made from.
    like: str
    quality: str
    tag: str
    titles: tuple[Any, ...]
    plex: str
    #: The provider of that library, by its path (`double_feed.PROVIDERS`).
    catalogue: str = "plex"

    @property
    def movies(self) -> bool:
        return isinstance(self.titles[0], Movie)


ARRS = {
    "radarr": Server(
        folder="/media/movies", category="movies", like="HD-1080p",
        profile="1080p for the television", quality="Bluray-1080p", tag="family",
        plex="Movies",
        titles=(
            Movie(550, "Fight Club", there=True),
            Movie(603, "The Matrix", there=True),
            Movie(27205, "Inception"),
            Movie(680, "Pulp Fiction"),
            Movie(438631, "Dune", there=True),
            Movie(329865, "Arrival", monitored=False),
        ),
    ),
    "radarr-4k": Server(
        folder="/media/movies-4k", category="movies-4k", like="Ultra-HD",
        profile="2160p for the projector", quality="Bluray-2160p", tag="projector",
        plex="Movies 4K",
        titles=(
            Movie(438631, "Dune"),
            Movie(335984, "Blade Runner 2049"),
            Movie(603, "The Matrix", there=True),
            Movie(157336, "Interstellar"),
            Movie(27205, "Inception", there=True),
        ),
    ),
    "sonarr": Server(
        folder="/media/series", category="tv", like="HD-1080p",
        profile="Series in 1080p", quality="Bluray-1080p", tag="weeknights",
        plex="TV Shows",
        titles=(
            Show(78874, "Firefly", there=2),
            Show(360893, "Chernobyl", there=5),
            Show(76885, "Cowboy Bebop", there=1),
        ),
    ),
    "sonarr-anime": Server(
        folder="/media/anime", category="anime", like="HD-1080p",
        profile="Anime with subtitles", quality="Bluray-1080p", tag="subtitled",
        plex="Anime", catalogue="plex-anime",
        titles=(
            Show(76885, "Cowboy Bebop", kind="anime", there=4),
            Show(79089, "Samurai Champloo", kind="anime", there=1),
            Show(81797, "One Piece", kind="anime", monitor="future"),
        ),
    ),
}

HD, UHD, TV, ANIME = 2040, 2045, 5040, 5070


@dataclass(frozen=True)
class Release:
    key: str
    title: str
    category: int
    size: int
    #: What is behind it: `movie` and `movie-4k` can be imported, a `sample` is
    #: too short to be, `gone` has no article left and `slow` takes hours.
    file: str = "movie"
    #: The arr it is handed to. The others are there to be searched for.
    to: str = ""
    #: What its file is called, when that is not the release's name.
    inside: str = ""

    @property
    def stays(self) -> bool:
        """Whether its arr leaves it for a person to import."""
        return self.file == "sample" or bool(self.inside)


#: Handed over first, one by one, and waited for.
SETTLED = (
    Release("blade-runner", "Blade.Runner.2049.2017.2160p.WEB-DL.DDP5.1.H.265-CUPOLA",
            UHD, 24 * GB, "movie-4k", "radarr-4k"),
    Release("bebop-05", "[CUPOLA] Cowboy Bebop - 05 (1080p)", ANIME, 2 * GB,
            to="sonarr-anime"),
    Release("pulp-sample", "Pulp.Fiction.1994.1080p.BluRay.x264-CUPOLA", HD, 12 * GB,
            "sample", "radarr"),
    # Called episode 2, and episode 4 inside.
    Release("champloo-02", "[CUPOLA] Samurai Champloo - 02 (1080p)", ANIME, 2 * GB,
            to="sonarr-anime", inside="[CUPOLA] Samurai Champloo - 04 (1080p)"),
    Release("inception-gone", "Inception.2010.1080p.WEB-DL.H.264-GONE", HD, 9 * GB,
            "gone", "radarr"),
    Release("interstellar-gone", "Interstellar.2014.2160p.WEB-DL.H.265-GONE", UHD,
            30 * GB, "gone", "radarr-4k"),
)
#: Handed over last, in this order: the first takes hours, and the rest wait.
WAITING = (
    Release("dune-4k", "Dune.2021.2160p.WEB-DL.DDP5.1.H.265-CUPOLA", UHD, 28 * GB,
            "slow", "radarr-4k"),
    Release("firefly-03", "Firefly.S01E03.1080p.WEB-DL.DDP5.1.H.264-CUPOLA", TV,
            3 * GB, to="sonarr"),
    Release("champloo-03", "[CUPOLA] Samurai Champloo - 03 (1080p)", ANIME, 2 * GB,
            to="sonarr-anime"),
    Release("inception", "Inception.2010.1080p.BluRay.x264-CUPOLA", HD, 11 * GB,
            to="radarr"),
)
PAUSED = "inception"
TO_FIND = (
    Release("interstellar-4k", "Interstellar.2014.2160p.BluRay.x265-CUPOLA", UHD,
            45 * GB, "movie-4k"),
    Release("interstellar", "Interstellar.2014.1080p.BluRay.x264-CUPOLA", HD, 14 * GB),
    Release("arrival-4k", "Arrival.2016.2160p.BluRay.x265-CUPOLA", UHD, 40 * GB,
            "movie-4k"),
    Release("arrival", "Arrival.2016.1080p.BluRay.x264-CUPOLA", HD, 10 * GB),
    Release("bebop-06-tv", "Cowboy.Bebop.S01E06.1080p.BluRay.x264-CUPOLA", TV, 2 * GB),
    Release("bebop-06", "[CUPOLA] Cowboy Bebop - 06 (1080p)", ANIME, 2 * GB),
)
#: What the indexer calls new: nothing the house follows.
NEWS = (
    Release("news-movie", "Somebody.Elses.Movie.2001.2160p.WEB-DL.H.265-CUPOLA", UHD,
            20 * GB),
    Release("news-movie-hd", "Somebody.Elses.Movie.2001.1080p.WEB-DL.H.264-CUPOLA", HD,
            8 * GB),
    Release("news-show", "Somebody.Elses.Show.S09E09.1080p.WEB-DL.H.264-CUPOLA", TV,
            2 * GB),
    Release("news-anime", "[CUPOLA] Somebody Elses Anime - 99 (1080p)", ANIME, 2 * GB),
)

#: How long a file has to be for an arr not to call it a sample, and the frames
#: it is made of: one every ten seconds weighs nothing.
LONG_ENOUGH, SAMPLE = 700, 4
#: At three seconds each, one after the other: more than three hours.
SLOW_ARTICLES, SLOW_ARTICLE = 4000, 4096


def wait_for(what: str, probe: Callable[[], Any], seconds: float = 180) -> Any:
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


# ------------------------------------------------------------------- the files


def make_videos() -> dict[str, Path]:
    """One small file of each kind; everything else is a copy of one of them."""
    folder = HOUSE.state / "feed" / "usenet" / "files"
    folder.mkdir(parents=True, exist_ok=True)
    hdr = ("log-level=error:colorprim=bt2020:transfer=smpte2084:colormatrix=bt2020nc:"
           "hdr10=1:max-cll=1000,400:master-display=G(13250,34500)B(7500,3000)"
           "R(34000,16000)WP(15635,16450)L(10000000,1)")
    x264 = ["-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p"]
    x265 = ["-c:v", "libx265", "-preset", "ultrafast", "-pix_fmt", "yuv420p10le",
            "-x265-params", hdr]
    made = {}
    for name, size, seconds, codec in (
        ("movie", "1920x1080", LONG_ENOUGH, x264),
        ("movie-4k", "3840x2160", LONG_ENOUGH, x265),
        ("sample", "1920x1080", SAMPLE, x264),
    ):
        made[name] = folder / f"{name}.mkv"
        rate = "1/10" if seconds == LONG_ENOUGH else "2"
        drawn = subprocess.run(
            ["ffmpeg", "-y", "-loglevel", "error",
             "-f", "lavfi", "-i", f"color=c=0x283044:s={size}:r={rate}",
             "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo",
             "-t", str(seconds), *codec, "-c:a", "aac", "-b:a", "8k", str(made[name])],
            capture_output=True, text=True,
        )
        if drawn.returncode != 0:
            raise ScenarioError(f"the {name} file: {drawn.stderr.strip()[-300:]}")
    return made


def write_catalogue(library: dict[str, Any]) -> None:
    """What the indexer answers, and what Plex is told of the [library]."""
    releases = [
        {"key": one.key, "title": one.title, "category": one.category,
         "size": one.size, "news": one in NEWS,
         "date": "Sat, 05 Dec 2026 12:00:00 +0000"}
        for one in (*SETTLED, *WAITING, *TO_FIND, *NEWS)
    ]
    root = nntp_server.state_paths(HOUSE.state / "feed")["root"]
    made = root / f"{double_feed.CATALOGUE}.new"
    made.write_text(json.dumps({"releases": releases, "library": library}),
                    encoding="utf-8")
    made.replace(root / double_feed.CATALOGUE)


def write_feed(videos: dict[str, Path]) -> None:
    """The files of the news server, and the releases that lead to them."""
    state = HOUSE.state / "feed"
    specs = []
    for one in (*SETTLED, *WAITING, *TO_FIND, *NEWS):
        name = f"{one.inside or one.title}.mkv"
        if one.file == "slow":
            specs.append(nntp_server.FileSpec(
                one.key, name, SLOW_ARTICLES * SLOW_ARTICLE, SLOW_ARTICLE, slow=True))
        elif one.file == "gone":
            specs.append(nntp_server.FileSpec(
                one.key, name, 4 * nntp_server.PART_SIZE, missing_parts=(1, 2, 3, 4)))
        else:
            video = videos[one.file]
            specs.append(nntp_server.FileSpec(
                one.key, name, video.stat().st_size, source=f"files/{video.name}"))
    write_catalogue({"movies": [], "shows": []})
    # Last: the feed starts when both are there.
    nntp_server.write_manifest(state, specs)
    wait_for("the news server", feed_answers, 60)


def feed_answers() -> bool:
    try:
        status, _ = request(f"http://{HOUSE.house.address}:{nntp_server.HTTP_PORT}/health")
    except ScenarioError:
        return False
    return status == 200


# -------------------------------------------------------------------- SABnzbd


def sab(mode: str, **more: Any) -> dict[str, Any]:
    query = urllib.parse.urlencode(
        {"mode": mode, "output": "json", "apikey": SAB_KEY, **more})
    status, body = request(f"{HOUSE.address('sabnzbd')}/api?{query}", timeout=60)
    require_ok(status, body, f"SABnzbd's {mode}")
    if body.get("status") is False:
        raise ScenarioError(f"SABnzbd refused {mode}: {body.get('error')}")
    return body


def make_sabnzbd() -> None:
    for name, folder in {"download_dir": "/downloads/incomplete",
                         "complete_dir": "/downloads/complete"}.items():
        sab("set_config", section="misc", keyword=name, value=folder)
    for server in ARRS.values():
        sab("set_config", section="categories", name=server.category,
            dir=server.category)
    # One connection: a job starts when the one before it is done.
    sab("set_config", section="servers", name="news", host="127.0.0.1",
        port=nntp_server.NNTP_PORT, connections=1, ssl=0, enable=1, priority=0)


def jobs() -> dict[str, dict[str, Any]]:
    """The jobs of SABnzbd's queue, by name."""
    slots = sab("queue", start=0, limit=100)["queue"]["slots"]
    return {slot["filename"]: slot for slot in slots}


# ------------------------------------------------------------------ the four arrs


def form(service: str, what: str, implementation: str, values: dict[str, Any],
         name: str, **more: Any) -> None:
    schema = arr(service, f"/{what}/schema", f"{service}'s {what}s")
    made = next(one for one in schema if one["implementation"] == implementation)
    for field in made["fields"]:
        if field["name"] in values:
            field["value"] = values[field["name"]]
    arr(service, f"/{what}?forceSave=true", f"{service}'s {name}",
        {**made, "name": name, **more})


def set_up(service: str, server: Server) -> None:
    (HOUSE.state / server.folder.lstrip("/")).mkdir(parents=True, exist_ok=True)
    arr(service, "/rootfolder", f"{service}'s folder", {"path": server.folder})

    # Its own profile and no other: number 7 on all four, and never the same.
    before = arr(service, "/qualityprofile", f"{service}'s profiles")
    like = next(one for one in before if one["name"] == server.like)
    arr(service, "/qualityprofile", f"{service}'s profile",
        {**{k: v for k, v in like.items() if k != "id"}, "name": server.profile})
    for one in before:
        arr(service, f"/qualityprofile/{one['id']}", "a profile", method="DELETE")
    arr(service, "/tag", f"{service}'s tag", {"label": server.tag})

    naming = arr(service, "/config/naming", f"{service}'s names")
    if server.movies:
        naming.update(
            renameMovies=True,
            movieFolderFormat="{Movie CleanTitle} ({Release Year}) {tmdb-{TmdbId}}",
            standardMovieFormat="{Movie CleanTitle} ({Release Year}) [{Quality Full}]")
    else:
        naming.update(
            renameEpisodes=True,
            seriesFolderFormat="{Series TitleYear} {tvdb-{TvdbId}}")
    arr(service, "/config/naming", f"{service}'s names", naming, "PUT")
    # The releases say how big such a movie is, and this disk is a small one.
    media = arr(service, "/config/mediamanagement", f"{service}'s files")
    arr(service, "/config/mediamanagement", f"{service}'s files",
        {**media, "skipFreeSpaceCheckWhenImporting": True}, "PUT")
    # A download that failed is not looked for again: it stays to be read about.
    clients = arr(service, "/config/downloadclient", f"{service}'s clients")
    clients.update(autoRedownloadFailed=False,
                   autoRedownloadFailedFromInteractiveSearch=False)
    arr(service, "/config/downloadclient", f"{service}'s clients", clients, "PUT")

    form(service, "downloadclient", "Sabnzbd",
         {"host": "127.0.0.1", "port": HOUSE.house.services["sabnzbd"],
          "apiKey": SAB_KEY, "movieCategory": server.category,
          "tvCategory": server.category}, "SABnzbd", enable=True)
    wanted = {"radarr": ([HD], []), "radarr-4k": ([UHD], []),
              "sonarr": ([TV], []), "sonarr-anime": ([TV], [ANIME])}[service]
    form(service, "indexer", "Newznab",
         {"baseUrl": double_feed.INDEXER, "apiPath": "/api",
          "categories": wanted[0], "animeCategories": wanted[1]},
         "Home index", enableRss=True, enableAutomaticSearch=True,
         enableInteractiveSearch=True)


def add_movies(service: str, server: Server, video: Path) -> None:
    for movie in server.titles:
        found = arr(service, f"/movie/lookup/tmdb?tmdbId={movie.tmdb}", movie.title)
        made = arr(service, "/movie", f"adding {movie.title}", {
            **found, "qualityProfileId": 7, "rootFolderPath": server.folder,
            "monitored": movie.monitored, "minimumAvailability": "released",
            "tags": [1] if movie.tmdb in (603, 438631) else [],
            "addOptions": {"searchForMovie": False}})
        if movie.there:
            folder = HOUSE.state / made["path"].lstrip("/")
            folder.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(
                video, folder / f"{movie.title} ({found['year']}) [{server.quality}].mkv")
            arr(service, "/command", "a rescan",
                {"name": "RescanMovie", "movieId": made["id"]})
    there = sum(movie.there for movie in server.titles)
    wait_for(f"{service} taking its files", lambda: files_of(service) == there)


def add_shows(service: str, server: Server, video: Path) -> None:
    for show in server.titles:
        found = arr(service, f"/series/lookup?term=tvdb%3A{show.tvdb}", show.title)[0]
        made = arr(service, "/series", f"adding {show.title}", {
            **found, "qualityProfileId": 7, "rootFolderPath": server.folder,
            "monitored": True, "seasonFolder": True, "seriesType": show.kind,
            "tags": [1] if show.tvdb == 76885 else [],
            "addOptions": {"monitor": show.monitor, "searchForMissingEpisodes": False}})
        wait_for(f"the episodes of {show.title}",
                 lambda made=made: episodes_of(service, made["id"]))
        if show.there:
            folder = HOUSE.state / made["path"].lstrip("/") / "Season 01"
            folder.mkdir(parents=True, exist_ok=True)
            for number in range(1, show.there + 1):
                name = f"{show.title} - S01E{number:02} [{server.quality}].mkv"
                shutil.copyfile(video, folder / name)
            arr(service, "/command", "a rescan",
                {"name": "RescanSeries", "seriesId": made["id"]})
    there = sum(show.there for show in server.titles)
    wait_for(f"{service} taking its files", lambda: files_of(service) == there)


def files_of(service: str) -> int:
    if ARRS[service].movies:
        movies = arr(service, "/movie", f"{service}'s movies")
        return sum(1 for movie in movies if movie.get("hasFile"))
    series = arr(service, "/series", f"{service}'s series")
    return sum((one.get("statistics") or {}).get("episodeFileCount") or 0
               for one in series)


def episodes_of(service: str, series: int) -> list[dict[str, Any]]:
    return arr(service, f"/episode?seriesId={series}", "a show's episodes")


def library() -> dict[str, Any]:
    """Every title of the four arrs as Plex's catalogue has it, once each."""
    movies: dict[int, dict[str, Any]] = {}
    shows: dict[int, dict[str, Any]] = {}
    for service, server in ARRS.items():
        if server.movies:
            for movie in arr(service, "/movie", f"{service}'s movies"):
                movies[movie["tmdbId"]] = {
                    "tmdb": movie["tmdbId"], "title": movie["title"],
                    "date": str(movie.get("inCinemas") or movie["year"])[:10],
                    "summary": movie.get("overview", "")}
            continue
        for show in arr(service, "/series", f"{service}'s series"):
            episodes = episodes_of(service, show["id"])
            shows[show["tvdbId"]] = {
                "tvdb": show["tvdbId"], "title": show["title"],
                "date": show["firstAired"][:10], "summary": show.get("overview", ""),
                "episodes": [
                    {"season": one["seasonNumber"], "number": one["episodeNumber"],
                     "title": one["title"], "tvdb": one["tvdbId"],
                     "date": one.get("airDate") or show["firstAired"][:10],
                     "summary": one.get("overview", "")}
                    # A long show is known by the first of its seasons.
                    for one in episodes if one["seasonNumber"] < 5]}
    return {"movies": list(movies.values()), "shows": list(shows.values())}


# ------------------------------------------------------------------ the downloads


def hand_over(release: Release) -> str:
    """Give [release] to its arr as an indexer would, and answer its job's id."""
    known = {row.get("downloadId") for row in history(release.to, "grabbed")}
    decisions = arr(release.to, "/release/push", release.title, {
        "title": release.title,
        "downloadUrl": f"{double_feed.INDEXER}/nzb/{release.key}.nzb",
        "protocol": "usenet", "publishDate": "2026-12-05T12:00:00Z",
        "size": release.size, "indexer": "Home index"})
    refused = [why for one in decisions or [] for why in one.get("rejections") or []]
    if refused:
        raise ScenarioError(f"{release.to} would not take {release.title}: {refused}")
    return wait_for(
        f"{release.to} handing over {release.title}",
        lambda: next((row["downloadId"] for row in history(release.to, "grabbed")
                      if row.get("downloadId") not in known), ""), 60)


def history(service: str, event: str) -> list[dict[str, Any]]:
    rows = arr(service, "/history?pageSize=200", f"{service}'s history")["records"]
    return [row for row in rows if row["eventType"] == event]


def queue(service: str) -> list[dict[str, Any]]:
    unknown = ("includeUnknownMovieItems" if ARRS[service].movies
               else "includeUnknownSeriesItems")
    return arr(service, f"/queue?pageSize=200&{unknown}=true",
               f"{service}'s queue")["records"]


def stuck(service: str) -> list[dict[str, Any]]:
    return [row for row in queue(service)
            if row.get("trackedDownloadState") in ("importPending", "importBlocked")
            and row.get("statusMessages")]


def refused(service: str) -> int:
    return arr(service, "/blocklist?pageSize=1", f"{service}'s blocklist")["totalRecords"]


def make_downloads() -> None:
    for release in SETTLED:
        hand_over(release)
    wait_for("the imports", lambda: history("radarr-4k", "downloadFolderImported")
             and history("sonarr-anime", "downloadFolderImported"), 300)
    wait_for("what cannot be imported",
             lambda: stuck("radarr") and stuck("sonarr-anime"), 300)
    wait_for("what failed", lambda: refused("radarr") and refused("radarr-4k"), 300)
    ids = {release.key: hand_over(release) for release in WAITING}
    sab("queue", name="pause", value=ids[PAUSED])
    wait_for("every arr finding its own in the queue", lambda: not wrong_queues())


def wrong_queues() -> list[str]:
    wrong = []
    here = jobs()
    waiting = {one.title: one for one in WAITING}
    if set(here) != set(waiting):
        wrong.append(f"SABnzbd's queue holds {sorted(here)}")
    for name, job in here.items():
        if name not in waiting:
            continue
        release = waiting[name]
        # The ones that wait for their turn read the same as the first.
        said = "Paused" if release.key == PAUSED else "Downloading"
        if job["status"] != said:
            wrong.append(f"{name} is {job['status']} in SABnzbd, not {said}")
        if job["cat"] != ARRS[release.to].category:
            wrong.append(f"{name} is in SABnzbd's {job['cat']}")
    for service in ARRS:
        rows = {row["title"] for row in queue(service)}
        its = {one.title for one in WAITING if one.to == service} | {
            one.title for one in SETTLED if one.to == service and one.stays}
        if rows != its:
            wrong.append(f"{service}'s queue holds {sorted(rows)}, not {sorted(its)}")
    return wrong


# ----------------------------------------------------------------------- Plex


def plex(path: str, what: str, method: str = "GET", **query: Any) -> Any:
    address = HOUSE.address("plex") + path
    if query:
        address += "?" + urllib.parse.urlencode(query)
    status, body = request(address, method=method, timeout=60)
    require_ok(status, body, what)
    return (body or {}).get("MediaContainer", {}) if isinstance(body, dict) else {}


def make_plex() -> None:
    # A Plex nobody signed in answers its own machine only, until it is told.
    opened = subprocess.run(
        ["docker", "exec", f"{HOUSE.house.project}-plex-1", "curl", "-fsS", "-X", "PUT",
         "http://127.0.0.1:32400/:/prefs?"
         + urllib.parse.urlencode({"allowedNetworks": PLEX_HOUSE})],
        capture_output=True, text=True)
    if opened.returncode != 0:
        raise ScenarioError(f"Plex's networks: {opened.stderr.strip()[-300:]}")
    for at, (provider, title) in double_feed.PROVIDERS.items():
        plex("/media/providers/metadata", title, "POST",
             uri=f"{double_feed.INDEXER}/{at}")
        plex("/media/providers/metadata/group", title, "POST", title=title,
             primaryIdentifier=provider)
    groups = {
        one["primaryIdentifier"]: one["id"]
        for one in plex("/media/providers/metadata/group", "Plex's catalogues")[
            "MetadataAgentProviderGroup"]}
    for server in ARRS.values():
        provider, _ = double_feed.PROVIDERS[server.catalogue]
        plex("/library/sections", f"Plex's {server.plex}", "POST",
             name=server.plex, type=1 if server.movies else 2, language="en-US",
             agent=provider, metadataAgentProviderGroupId=groups[provider],
             scanner="Plex Movie" if server.movies else "Plex TV Series",
             location=server.folder)
    wait_for("Plex reading its four libraries", lambda: not wrong_plex(), 300)


def wrong_plex() -> list[str]:
    wrong = []
    held = {one["title"]: one["key"]
            for one in plex("/library/sections", "Plex's libraries").get("Directory", [])}
    for service, server in ARRS.items():
        if server.plex not in held:
            wrong.append(f"Plex has no {server.plex}")
            continue
        items = plex(f"/library/sections/{held[server.plex]}/all", server.plex,
                     includeGuids=1).get("Metadata", [])
        ids = {guid["id"] for item in items for guid in item.get("Guid", [])}
        wanted = titles_there(service)
        if ids != wanted or len(items) != len(wanted):
            wrong.append(f"Plex's {server.plex} holds {sorted(ids)}, {len(items)} items")
    return wrong


def titles_there(service: str) -> set[str]:
    """What [service] has files of, as Plex writes it."""
    server = ARRS[service]
    imported = {"radarr-4k": {"tmdb://335984"}}.get(service, set())
    return imported | {
        f"tmdb://{one.tmdb}" if server.movies else f"tvdb://{one.tvdb}"
        for one in server.titles if one.there}


# -------------------------------------------------------------- the whole house


def make() -> None:
    keys = HOUSE.wait_for_keys(ARRS)
    make_sabnzbd()
    videos = make_videos()
    write_feed(videos)
    for service, server in ARRS.items():
        set_up(service, server)
        if server.movies:
            add_movies(service, server,
                       videos["movie-4k" if service == "radarr-4k" else "movie"])
        else:
            add_shows(service, server, videos["movie"])
        print(f"[testlab] double: {service} has its {len(server.titles)} titles")
    write_catalogue(library())
    make_downloads()
    print("[testlab] double: SABnzbd works for the four of them")
    make_plex()
    print("[testlab] double: Plex has its four libraries")
    HOUSE.write_down({
        **{variable(name): key for name, key in keys.items()},
        variable("sabnzbd"): SAB_KEY,
        # Any would do: nobody signed in to this Plex.
        variable("plex"): "cupola-lab"})


def check() -> list[str]:
    """What is not as this house should be, in words."""
    wrong: list[str] = []
    numbers: dict[str, list[int]] = {}
    for service, server in ARRS.items():
        what = "/movie" if server.movies else "/series"
        held = sorted(arr(service, what, f"{service}'s titles"), key=lambda one: one["id"])
        numbers[service] = [one["tmdbId" if server.movies else "tvdbId"] for one in held]
        wanted = [one.tmdb if server.movies else one.tvdb for one in server.titles]
        if numbers[service] != wanted or [one["id"] for one in held] != list(
                range(1, len(wanted) + 1)):
            wrong.append(f"{service} numbers its titles {numbers[service]}")
        there = sum(int(one.there) for one in server.titles) + (
            service in ("radarr-4k", "sonarr-anime"))
        if files_of(service) != there:
            wrong.append(f"{service} has {files_of(service)} files, not {there}")
        profiles = arr(service, "/qualityprofile", f"{service}'s profiles")
        if [(one["id"], one["name"]) for one in profiles] != [(7, server.profile)]:
            wrong.append(f"{service}'s profiles are {[one['name'] for one in profiles]}")
    for one, other in (("radarr", "radarr-4k"), ("sonarr", "sonarr-anime")):
        same = [here for here, there in zip(numbers[one], numbers[other]) if here == there]
        if same:
            wrong.append(f"{one} and {other} give {same} the same number")
    for service in ("radarr", "sonarr-anime"):
        wait_for(f"what {service} cannot import", lambda: stuck(service))
    for service in ("radarr", "radarr-4k"):
        if refused(service) != 1:
            wrong.append(f"{service} blocked {refused(service)} releases, not 1")
    try:
        wait_for("the four queues", lambda: not wrong_queues())
    except ScenarioError:
        wrong += wrong_queues()
    wrong += wrong_plex()
    known = HOUSE.written()
    wrong += [f"{name}'s key is not the one written down" for name in ARRS
              if known.get(variable(name)) != HOUSE.key_of(name)]
    return wrong


def main() -> int:
    parser = argparse.ArgumentParser(description="The house with two of each.")
    parser.add_argument("--check", action="store_true")
    if parser.parse_args().check:
        wrong = check()
        print("; ".join(wrong) or "two Radarr and two Sonarr, and none like its twin")
        return 1 if wrong else 0
    make()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
