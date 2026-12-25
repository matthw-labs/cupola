"""What the double house's indexer and catalogue answer, with no server up."""

from __future__ import annotations

import unittest

import double
import double_feed
import nntp_server


def titles(**query: str) -> list[str]:
    return [one.title for one in (*double.SETTLED, *double.TO_FIND, *double.NEWS)
            if double_feed.found({"title": one.title, "category": one.category,
                                  "news": one in double.NEWS}, query)]


class Indexer(unittest.TestCase):
    def test_a_search_answers_what_it_names_in_its_categories(self) -> None:
        self.assertEqual(titles(q="Interstellar 2014", cat="2040"),
                         ["Interstellar.2014.1080p.BluRay.x264-CUPOLA"])
        self.assertEqual(titles(q="Cowboy Bebop 06", cat="5070"),
                         ["[CUPOLA] Cowboy Bebop - 06 (1080p)"])
        self.assertEqual(titles(q="Cowboy Bebop", season="1", ep="6", cat="5040"),
                         ["Cowboy.Bebop.S01E06.1080p.BluRay.x264-CUPOLA"])

    def test_the_feed_is_never_empty_and_never_of_the_house(self) -> None:
        for server, category in (("radarr", "2040"), ("radarr-4k", "2045"),
                                 ("sonarr", "5040"), ("sonarr-anime", "5070")):
            news = titles(cat=category)
            self.assertEqual(len(news), 1, server)
            self.assertIn("Somebody", news[0].replace(".", " "))


class Catalogue(unittest.TestCase):
    def setUp(self) -> None:
        self.shelf = double_feed.Shelf(double_feed.ANIME_PROVIDER, {
            "movies": [{"tmdb": 335984, "title": "Blade Runner 2049",
                        "date": "2017-10-04"}],
            "shows": [{"tvdb": 76885, "title": "Cowboy Bebop", "date": "1998-04-03",
                       "episodes": [{"season": 1, "number": 5, "title": "Five",
                                     "tvdb": 9, "date": "1998-05-01"}]}]})

    def guids(self, **asked: object) -> list[str]:
        return [one["guid"].split("://")[1] for one in self.shelf.match(asked)]

    def test_a_title_is_known_by_its_folder_its_id_or_its_name(self) -> None:
        # What Plex sends for this one: its year is taken for the 2049.
        self.assertEqual(
            self.guids(type=1, title="Blade Runner 2049 2017",
                       filename="Blade Runner 2049 (2017) {tmdb-335984}/a.mkv"),
            ["movie/movie-335984"])
        self.assertEqual(
            self.guids(type=2, title="tvdb-76885",
                       guid="com.plexapp.agents.thetvdb://76885?lang=en"),
            ["show/show-76885"])
        self.assertEqual(self.guids(type=2, title="cowboy bebop (1998)"),
                         ["show/show-76885"])
        self.assertEqual(self.guids(type=1, title="Dune"), [])

    def test_an_episode_names_its_season_and_its_show(self) -> None:
        self.assertEqual(
            self.guids(type=4, grandparentTitle="Cowboy Bebop", parentIndex=1, index=5),
            ["episode/episode-76885-1-5"])
        episode = self.shelf.entries["episode-76885-1-5"]
        self.assertEqual(episode["parentRatingKey"], "season-76885-1")
        self.assertEqual(episode["grandparentRatingKey"], "show-76885")
        self.assertEqual(self.shelf.below("season-76885-1"), [episode])


class Files(unittest.TestCase):
    def test_every_release_has_a_name_of_its_own(self) -> None:
        releases = (*double.SETTLED, *double.WAITING, *double.TO_FIND, *double.NEWS)
        for what in ("key", "title"):
            values = [getattr(one, what) for one in releases]
            self.assertEqual(len(values), len(set(values)), what)

    def test_a_slow_job_outlasts_a_visit(self) -> None:
        hours = double.SLOW_ARTICLES * nntp_server.SLOW_ARTICLE_DELAY / 3600
        self.assertGreater(hours, 3)


if __name__ == "__main__":
    unittest.main()
