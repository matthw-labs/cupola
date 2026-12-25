#!/usr/bin/env python3
"""What the `double` house has outside: news server, indexer, and a catalogue.

One process inside the house (`compose/double.yml`), so nothing it says leaves
the lab and nothing outside can change what the house is:

* the news server and the NZBs of `nntp_server.py`, on its own ports;
* `/api`, a Newznab indexer with the releases the seed wrote down. A search
  answers those that match; a feed with no search in it answers two releases of
  nothing the house follows, because an indexer with nothing new is reported as
  a broken one;
* `/plex` and `/plex-anime`, two metadata providers for Plex. A server nobody
  signed in is given no metadata by plex.tv, and then no title of it says which
  movie it is: the ids every other service speaks come from here. Two, because
  whoever keeps their anime apart keeps it on a catalogue of its own.

What it serves is written by `double.py` under `<state>/usenet`: `manifest.json`
(the files) and `catalogue.json` (the releases, and the library once the arrs
have one). Until they are there it waits.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import time
import unicodedata
import urllib.parse
from pathlib import Path
from typing import Any
from xml.sax.saxutils import escape, quoteattr

import nntp_server

INDEXER = f"http://127.0.0.1:{nntp_server.HTTP_PORT}"
#: Plex takes a provider only under a name like these.
PROVIDER = "tv.plex.agents.custom.cupola.lab"
ANIME_PROVIDER = "tv.plex.agents.custom.cupola.anime"
#: The providers, by the path each is at, and what Plex calls them.
PROVIDERS = {"plex": (PROVIDER, "The lab's catalogue"),
             "plex-anime": (ANIME_PROVIDER, "The lab's anime")}
#: What Plex calls an id somebody typed in its Fix Match (`tmdb-603`).
SOURCES = {"themoviedb": "tmdb", "thetvdb": "tvdb"}
CATALOGUE = "catalogue.json"

CAPS = """<?xml version="1.0" encoding="UTF-8"?>
<caps><server title="Home index"/><limits max="100" default="100"/>
<searching><search available="yes" supportedParams="q"/>
<tv-search available="yes" supportedParams="q,season,ep"/>
<movie-search available="yes" supportedParams="q"/></searching>
<categories><category id="2000" name="Movies"><subcat id="2040" name="HD"/>
<subcat id="2045" name="UHD"/></category>
<category id="5000" name="TV"><subcat id="5040" name="HD"/>
<subcat id="5070" name="Anime"/></category></categories></caps>"""


def words(text: str) -> list[str]:
    plain = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode()
    return re.findall(r"[a-z0-9]+", plain.lower())


def found(release: dict[str, Any], query: dict[str, str]) -> bool:
    """Whether a search of an arr is for [release]."""
    wanted = {int(one) for one in query.get("cat", "").split(",") if one.isdigit()}
    category = release["category"]
    if wanted and not wanted & {category, category // 1000 * 1000}:
        return False
    asked = words(query.get("q", ""))
    if not asked:
        return bool(release.get("news")) and "season" not in query
    held = words(release["title"])
    if release.get("news") or not set(asked) <= set(held):
        return False
    if "season" in query:
        episode = f"e{int(query['ep']):02}" if query.get("ep") else ""
        return any(
            word.startswith(f"s{int(query['season']):02}{episode}") for word in held
        )
    return True


def feed(releases: list[dict[str, Any]]) -> str:
    items = "".join(
        f"<item><title>{escape(one['title'])}</title>"
        f"<guid isPermaLink=\"false\">{one['key']}</guid>"
        f"<link>{INDEXER}/nzb/{one['key']}.nzb</link>"
        f"<pubDate>{one['date']}</pubDate>"
        f"<enclosure url={quoteattr(INDEXER + '/nzb/' + one['key'] + '.nzb')} "
        f"length=\"{one['size']}\" type=\"application/x-nzb\"/>"
        f"<newznab:attr name=\"category\" value=\"{one['category']}\"/>"
        f"<newznab:attr name=\"size\" value=\"{one['size']}\"/></item>"
        for one in releases
    )
    return (
        '<?xml version="1.0" encoding="UTF-8"?><rss version="2.0" '
        'xmlns:newznab="http://www.newznab.com/DTD/2010/feeds/attributes/">'
        f"<channel><title>Home index</title>{items}</channel></rss>"
    )


class Shelf:
    """The library as Plex asks for it: movies, shows, seasons and episodes."""

    KINDS = {1: "movie", 2: "show", 3: "season", 4: "episode"}

    def __init__(self, provider: str, library: dict[str, Any]) -> None:
        self.provider = provider
        self.entries: dict[str, dict[str, Any]] = {}
        self.children: dict[str, list[str]] = {}
        for movie in library["movies"]:
            self._add("movie", f"movie-{movie['tmdb']}", movie["title"], movie["date"],
                      [f"tmdb://{movie['tmdb']}"], movie)
        for show in library["shows"]:
            above = self._add("show", f"show-{show['tvdb']}", show["title"],
                              show["date"], [f"tvdb://{show['tvdb']}"], show)
            for episode in show["episodes"]:
                number = episode["season"]
                key = f"season-{show['tvdb']}-{number}"
                season = self.entries.get(key) or self._add(
                    "season", key, f"Season {number}" if number else "Specials",
                    episode["date"], [], {}, above, index=number)
                self._add(
                    "episode", f"episode-{show['tvdb']}-{number}-{episode['number']}",
                    episode["title"], episode["date"], [f"tvdb://{episode['tvdb']}"],
                    episode, season, index=episode["number"])

    def _add(self, kind: str, key: str, title: str, date: str, ids: list[str],
             source: dict[str, Any], above: dict[str, Any] | None = None,
             **more: Any) -> dict[str, Any]:
        entry: dict[str, Any] = {
            "ratingKey": key,
            "key": f"/library/metadata/{key}"
            + ("/children" if kind in ("show", "season") else ""),
            "guid": f"{self.provider}://{kind}/{key}",
            "type": kind,
            "title": title,
            "originallyAvailableAt": date,
            "year": int(date[:4]),
            "summary": source.get("summary", ""),
            **({"Guid": [{"id": one} for one in ids]} if ids else {}),
            **more,
        }
        if above:
            for name in ("RatingKey", "Key", "Guid", "Type", "Title"):
                own = name[0].lower() + name[1:]
                entry[f"parent{name}"] = above[own]
                if kind == "episode":
                    entry[f"grandparent{name}"] = above[f"parent{name}"]
            if kind == "episode":
                entry["parentIndex"] = above["index"]
            self.children.setdefault(above["ratingKey"], []).append(key)
        self.entries[key] = entry
        return entry

    def below(self, key: str) -> list[dict[str, Any]]:
        return [self.entries[one] for one in self.children.get(key, [])]

    def match(self, asked: dict[str, Any]) -> list[dict[str, Any]]:
        kind = self.KINDS.get(int(asked.get("type") or 0))
        title = {"season": "parentTitle", "episode": "grandparentTitle"}.get(
            kind or "", "title")
        name = words(re.sub(r"\(\d{4}\)|\{[^}]*\}", " ", str(asked.get(title) or "")))
        # The folder says which title it is, and whoever asks by an id says it
        # too. Plex's own reading of a name takes the 2049 of a movie for its year.
        said = re.findall(r"\{(tmdb|tvdb)-(\d+)\}", str(asked.get("filename") or ""))
        said += re.findall(r"^(?:com\.plexapp\.agents\.)?(\w+)://(\d+)",
                           str(asked.get("guid") or ""))
        for source, number in said:
            source = SOURCES.get(source, source)
            entry = self.entries.get(f"{kind}-{number}")
            if entry and entry["Guid"][0]["id"] == f"{source}://{number}":
                return [entry]
        answers = []
        for entry in self.entries.values():
            if entry["type"] != kind or words(str(entry[title])) != name:
                continue
            if kind == "season" and entry["index"] != asked.get("index"):
                continue
            if kind == "episode" and (entry["parentIndex"], entry["index"]) != (
                asked.get("parentIndex"), asked.get("index")):
                continue
            answers.append(entry)
        return answers


class Catalogue:
    """`catalogue.json`, read again when the seed writes it again."""

    def __init__(self, path: Path) -> None:
        self.path = path
        self.written = 0
        self.releases: list[dict[str, Any]] = []
        self.shelves: dict[str, Shelf] = {}

    def read(self) -> Catalogue:
        written = self.path.stat().st_mtime_ns
        if written != self.written:
            document = json.loads(self.path.read_text(encoding="utf-8"))
            self.releases = document["releases"]
            self.shelves = {provider: Shelf(provider, document["library"])
                            for provider, _ in PROVIDERS.values()}
            self.written = written
        return self


class FeedHandler(nntp_server.HttpHandler):
    catalogue: Catalogue

    def do_GET(self) -> None:  # noqa: N802 - the HTTP verb is the name
        address = urllib.parse.urlsplit(self.path)
        query = dict(urllib.parse.parse_qsl(address.query))
        if address.path == "/api":
            if query.get("t") == "caps":
                body = CAPS
            else:
                body = feed([one for one in self.catalogue.read().releases
                             if found(one, query)])
            self._answer(200, body.encode(), "application/rss+xml; charset=utf-8")
            return
        at, _, path = address.path.strip("/").partition("/")
        if at in PROVIDERS:
            self._plex(*PROVIDERS[at], path, query)
            return
        super().do_GET()

    def do_POST(self) -> None:  # noqa: N802 - the HTTP verb is the name
        body = self.rfile.read(int(self.headers.get("Content-Length") or 0))
        at, _, path = self.path.split("?")[0].strip("/").partition("/")
        if at not in PROVIDERS or path != "library/metadata/matches":
            self._answer(404, b"not found", "text/plain")
            return
        asked = json.loads(body or b"{}")
        self.log_message("Plex asks %s for %s", at, json.dumps(asked))
        shelf = self.catalogue.read().shelves[PROVIDERS[at][0]]
        self._listing(shelf, shelf.match(asked), {})

    def _plex(self, provider: str, title: str, path: str,
              query: dict[str, str]) -> None:
        if not path:
            kinds = [{"type": number, "Scheme": [{"scheme": provider}]}
                     for number in Shelf.KINDS]
            self._json({"MediaProvider": {
                "identifier": provider, "title": title,
                "version": "1.0.0", "Types": kinds,
                "Feature": [
                    {"type": "metadata", "key": "/library/metadata"},
                    {"type": "match", "key": "/library/metadata/matches"},
                ]}})
            return
        key, _, what = path.removeprefix("library/metadata/").partition("/")
        shelf = self.catalogue.read().shelves[provider]
        entry = shelf.entries.get(key)
        if entry is None or what not in ("", "children", "grandchildren", "images"):
            self._answer(404, b"no such title", "text/plain")
            return
        below = shelf.below(key)
        if what == "children":
            self._listing(shelf, below, query)
        elif what == "grandchildren":
            self._listing(shelf, [each for one in below for each in
                                  shelf.below(one["ratingKey"])], query)
        elif what == "images":
            self._json({"MediaContainer": {"offset": 0, "totalSize": 0, "size": 0,
                                           "identifier": provider, "Image": []}})
        else:
            if query.get("includeChildren") == "1" and below:
                entry = {**entry, "Children": {"size": len(below), "Metadata": below}}
            self._listing(shelf, [entry], {})

    def _listing(self, shelf: Shelf, entries: list[dict[str, Any]],
                 query: dict[str, str]) -> None:
        def paged(name: str, otherwise: int) -> int:
            name = f"X-Plex-Container-{name}"
            return int(query.get(name) or self.headers.get(name) or otherwise)

        start = paged("Start", 0)
        shown = entries[start : start + paged("Size", 20 if query else len(entries))]
        self._json({"MediaContainer": {
            "offset": start, "totalSize": len(entries), "size": len(shown),
            "identifier": shelf.provider, "Metadata": shown}})

    def _json(self, document: dict[str, Any]) -> None:
        self._answer(200, json.dumps(document).encode(), "application/json")


def main() -> int:
    parser = argparse.ArgumentParser(description="What the double house has outside.")
    parser.add_argument("--state-dir", required=True)
    state = parser.parse_args().state_dir
    root: Path = nntp_server.state_paths(state)["root"]
    while not (root / "manifest.json").is_file() or not (root / CATALOGUE).is_file():
        time.sleep(1)
    FeedHandler.catalogue = Catalogue(root / CATALOGUE)
    nntp_server.serve(state, FeedHandler)
    return 0


if __name__ == "__main__":
    sys.exit(main())
