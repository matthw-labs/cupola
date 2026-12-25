"""The rules between the houses: what would go wrong without a word if one broke.

Run with the others by `test/tool/testlab_address_guard_test.dart`.
"""

from __future__ import annotations

import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import app_config
import houses
import lease
import personas
import testlab

SMALL = [house for house in houses.HOUSES.values() if house.small]
HERE = Path(__file__).resolve().parent


class Houses(unittest.TestCase):
    def test_every_profile_lives_in_one_house(self) -> None:
        homes = [name for house in houses.HOUSES.values() for name in house.app_profiles]
        self.assertEqual(sorted(homes), sorted(set(homes)))
        self.assertEqual({app_config.NEW, *homes}, set(app_config._TITLES))

    def test_nothing_of_one_house_is_anothers(self) -> None:
        for what in ("project", "root", "compose"):
            values = [getattr(house, what) for house in houses.HOUSES.values()]
            self.assertEqual(len(values), len(set(values)), what)

    def test_a_process_never_takes_another_houses_state(self) -> None:
        named = {"CUPOLA_TESTLAB_STATE_DIR": "/somewhere/else"}
        with mock.patch.dict(os.environ, named):
            for house in houses.HOUSES.values():
                values = houses.environment(house.name)
                self.assertEqual(values["CUPOLA_TESTLAB_HOUSE"], house.name)
                self.assertNotEqual(
                    values.get("CUPOLA_TESTLAB_STATE_DIR"), "/somewhere/else"
                )
                if house.small:
                    self.assertEqual(
                        values["CUPOLA_TESTLAB_STATE_DIR"], str(house.root / "state")
                    )

    def test_a_small_house_is_one_machine_that_publishes_nothing(self) -> None:
        # A published port would be the big house's, already taken.
        for house in SMALL:
            text = (houses.REPO_ROOT / house.compose).read_text(encoding="utf-8")
            self.assertIn(f"ipv4_address: {house.address}", text)
            services = re.split(
                r"(?m)^  (?=[a-z])", re.split(r"\n(?:networks|volumes):", text)[0]
            )[1:]
            told_of = set(house.services) - set(house.on_its_docker)
            self.assertEqual(
                {block.split(":")[0] for block in services},
                {"house", *told_of, *house.beneath},
            )
            for block in services:
                name = block.split(":")[0]
                if name == "house":
                    self.assertNotIn("ports:", block)
                    continue
                if "extends:" in block:
                    self.assertIn("ports: !reset []", block, name)
                self.assertNotIn("ports:", block.replace("ports: !reset []", ""), name)
                self.assertIn("network_mode: service:house", block, name)

    def test_the_second_address_leads_to_the_small_houses(self) -> None:
        script = (HERE / "server" / "lab.sh").read_text(encoding="utf-8")
        leads_to = re.search(r"(?m)^HOUSE_IP=(\S+)$", script)
        self.assertEqual({leads_to[1]}, {house.address for house in SMALL})

    def test_one_small_house_is_lent_at_a_time(self) -> None:
        first, second = SMALL[:2]
        with tempfile.TemporaryDirectory() as folder:
            books = {
                house.name: lease.LeaseBook(
                    Path(folder) / f"{house.name}.json", lambda: None
                )
                for house in houses.HOUSES.values()
            }
            with mock.patch.object(testlab.ControlHandler, "books", books):
                def ask(house: houses.House, *words: str, key: str = "") -> dict:
                    book = books[house.name]
                    return testlab.lease_command(house, book, list(words), key)

                held = ask(first, "take", "Ada", "10")["lease"]
                with self.assertRaisesRegex(lease.LeaseError, f"Ada.*{first.name}"):
                    ask(second, "take", "Bo", "10")
                # The big house is beside them, never in their way.
                ask(houses.HOUSES[houses.BIG], "take", "Bo", "10")
                ask(first, "release", key=held)
                with self.assertRaisesRegex(lease.LeaseError, "being put back"):
                    ask(second, "take", "Bo", "10")
                books[first.name].tick()
                ask(second, "take", "Bo", "10")

    def test_a_persona_is_given_only_what_the_card_names(self) -> None:
        for name in personas.names():
            persona = personas.load(name)
            house = houses.named(persona.house)
            self.assertIn(persona.profile, {app_config.NEW, *house.app_profiles})
            given = {}
            for line in persona.holds:
                given.update({key: f"<{key}>" for key in re.findall(r"{(\w+)}", line)})
            given.pop("host", None)
            card = persona.card("<host>", {**given, "THE_OPERATORS_KEY": "secret"})
            self.assertNotIn("secret", card)
            self.assertNotIn("{", card)
            self.assertNotIn(persona.verified_by, card)

    def test_the_command_starts_again_in_the_house_it_is_told(self) -> None:
        answer = subprocess.run(
            [sys.executable, "-B", str(HERE / "testlab.py"), "--house", "first-day",
             "app-config", "P1"],
            env={**os.environ, "CUPOLA_TESTLAB_REMOTE_DIR": "/nowhere"},
            text=True,
            capture_output=True,
        )
        self.assertEqual(answer.returncode, 2, answer.stderr)
        self.assertIn("P1 lives in the big house", answer.stderr)


if __name__ == "__main__":
    unittest.main()
