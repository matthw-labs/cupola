"""The lease, without a lab: `python3 -m unittest discover -s test/e2e/testlab`."""

import json
import stat
import tempfile
import threading
import unittest
from pathlib import Path

import lease


class LeaseBookTest(unittest.TestCase):
    def setUp(self) -> None:
        self.now = 1_000_000.0
        self.cleaned = 0
        self.failure: Exception | None = None
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "lease.json"
        self.book = self.open()

    def open(self) -> lease.LeaseBook:
        return lease.LeaseBook(self.path, self.clean, clock=lambda: self.now)

    def clean(self) -> None:
        if self.failure:
            raise self.failure
        self.cleaned += 1

    def test_a_second_holder_is_told_who_has_it_and_for_how_long(self) -> None:
        self.book.take("anna", 30, "requests")
        with self.assertRaisesRegex(lease.LeaseError, "anna .* 30 .*requests"):
            self.book.take("luca", 10)

    def test_only_its_own_key_opens_the_lab(self) -> None:
        with self.assertRaisesRegex(lease.LeaseError, "nobody"):
            self.book.require("anything")
        key = self.book.take("anna", 30)["lease"]
        self.assertEqual(self.book.require(key).holder, "anna")
        with self.assertRaisesRegex(lease.LeaseError, "anna"):
            self.book.require("another")

    def test_the_status_never_says_the_key(self) -> None:
        key = self.book.take("anna", 30)["lease"]
        self.assertNotIn(key, json.dumps(self.book.status()))
        self.assertEqual(stat.S_IMODE(self.path.stat().st_mode), 0o600)

    def test_giving_it_back_cleans_before_the_next_one(self) -> None:
        key = self.book.take("anna", 30)["lease"]
        self.book.release(key)
        with self.assertRaisesRegex(lease.LeaseError, "put back"):
            self.book.take("luca", 10)
        self.book.tick()
        self.assertEqual(self.cleaned, 1)
        self.assertEqual(self.book.take("luca", 10)["holder"], "luca")

    def test_a_lease_that_runs_out_cleans_too(self) -> None:
        key = self.book.take("anna", 30)["lease"]
        self.now += 29 * 60
        self.book.tick()
        self.assertEqual(self.cleaned, 0)
        self.now += 2 * 60
        with self.assertRaises(lease.LeaseError):
            self.book.require(key)
        self.book.tick()
        self.assertEqual((self.cleaned, self.book.status()["state"]), (1, "free"))

    def test_an_idle_lab_is_not_cleaned_over_and_over(self) -> None:
        for _ in range(3):
            self.book.tick()
        self.assertEqual(self.cleaned, 0)

    def test_a_failed_cleaning_is_said_and_tried_again_later(self) -> None:
        self.failure = RuntimeError("docker is away")
        self.book.release(self.book.take("anna", 30)["lease"])
        self.book.tick()
        self.assertIn("docker is away", self.book.status()["lastCleaningFailed"])
        with self.assertRaises(lease.LeaseError):
            self.book.take("luca", 10)
        self.failure = None
        self.book.tick()
        self.assertEqual(self.cleaned, 0, "not before its time")
        self.now += lease.RETRY_SECONDS
        self.book.tick()
        self.assertEqual(self.book.status(), {"state": "free"})

    def test_a_restart_remembers_the_holder_and_the_cleaning(self) -> None:
        key = self.book.take("anna", 30)["lease"]
        again = self.open()
        self.assertEqual(again.require(key).holder, "anna")
        again.release(key)
        third = self.open()
        self.assertEqual(third.status()["state"], "cleaning")
        third.tick()
        self.assertEqual(self.cleaned, 1)

    def test_a_file_nobody_can_read_means_a_cleaning(self) -> None:
        self.path.write_text("{half", encoding="utf-8")
        book = self.open()
        self.assertEqual(book.status()["state"], "cleaning")

    def test_a_lease_has_a_longest_length_even_extended(self) -> None:
        with self.assertRaises(lease.LeaseError):
            self.book.take("anna", lease.LONGEST_MINUTES + 1)
        key = self.book.take("anna", 30)["lease"]
        self.assertEqual(self.book.extend(key, 60)["minutesLeft"], 60)
        self.now += 50 * 60
        with self.assertRaises(lease.LeaseError):
            self.book.extend(key, lease.LONGEST_MINUTES)

    def test_the_status_answers_while_the_cleaning_runs(self) -> None:
        started, finish = threading.Event(), threading.Event()

        def slow() -> None:
            started.set()
            finish.wait(5)

        book = lease.LeaseBook(self.path, slow, clock=lambda: self.now)
        book.release(book.take("anna", 30)["lease"])
        worker = threading.Thread(target=book.tick)
        worker.start()
        self.assertTrue(started.wait(5))
        self.assertEqual(book.status()["state"], "cleaning")
        book.tick()
        finish.set()
        worker.join(5)
        self.assertEqual(book.status()["state"], "free")


if __name__ == "__main__":
    unittest.main()
