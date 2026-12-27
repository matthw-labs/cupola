"""The people the lab is for: one card each, in `personas/<name>.toml`.

A profile says what the app is connected to. A persona says who is holding it:
what they want, what they were given and what they do not know, which is where
an app that is only ever tested by its makers goes wrong.

~~~bash
python3 test/e2e/testlab/testlab.py persona list
python3 test/e2e/testlab/testlab.py persona enter beginner    # into their house
python3 test/e2e/testlab/testlab.py persona verify beginner   # for somebody else
~~~

`enter` takes the persona's house, brings it to where their day starts, sets the
app on the testlab's simulator up the way they have it, and prints the card with
what they hold. Whoever plays the part gets that and nothing more: how it is
verified is not on it, and neither is any key of the operator's. Who plays is
not who judges, so `verify` is for another reader.
"""

from __future__ import annotations

import string
import textwrap
import tomllib
from dataclasses import dataclass
from pathlib import Path

FOLDER = Path(__file__).resolve().parent / "personas"


@dataclass(frozen=True)
class Persona:
    name: str
    title: str
    house: str
    profile: str
    lives: str
    wants: str
    does_not_know: tuple[str, ...]
    holds: tuple[str, ...]
    verified_by: str
    #: What they hold it on: the testlab's simulator, or its emulator.
    phone: str = "iphone"
    #: How the phone is set up for them (`phone_settings.py`): as it comes, if
    #: nothing is said.
    settings: tuple[str, ...] = ()
    #: Commands of the lab that bring the house to where the day starts.
    before: tuple[tuple[str, ...], ...] = ()

    def card(self, host: str, credentials: dict[str, str]) -> str:
        """What the player reads, with the values the persona was given."""
        values = {"host": host, **credentials}
        holds = [string.Formatter().vformat(line, (), values) for line in self.holds]
        return "\n".join(
            [
                self.title,
                "",
                _wrapped(self.lives),
                "",
                f"Wants: {self.wants}",
                "",
                "Does not know:",
                *(f"  - {line}" for line in self.does_not_know),
                "",
                "Holds:",
                *(f"  - {line}" for line in holds),
            ]
        )


def _wrapped(text: str) -> str:
    return textwrap.fill(" ".join(text.split()), 78)


def names() -> list[str]:
    return sorted(path.stem for path in FOLDER.glob("*.toml"))


def load(name: str) -> Persona:
    if name not in names():
        raise SystemExit(
            f"testlab: no persona named {name!r}; there are: {', '.join(names())}"
        )
    card = tomllib.loads((FOLDER / f"{name}.toml").read_text(encoding="utf-8"))
    return Persona(
        name=name,
        does_not_know=tuple(card.pop("does_not_know")),
        holds=tuple(card.pop("holds")),
        settings=tuple(card.pop("settings", [])),
        before=tuple(tuple(command) for command in card.pop("before", [])),
        verified_by=_wrapped(card.pop("verified_by")),
        **card,
    )
