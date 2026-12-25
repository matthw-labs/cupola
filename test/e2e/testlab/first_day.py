#!/usr/bin/env python3
"""The first day: what three images make when somebody starts them once.

Nothing is configured here, on purpose. The only thing to do is write down what
a person would read off the services' own pages, the keys each made for itself,
in the house's `credentials.env`.

    python3 test/e2e/testlab/testlab.py --house first-day build-house
    python3 test/e2e/testlab/first_day.py --check   # what the doctor runs

The check is the house's definition: the moment one of these stops being empty,
it is not the first day any more.
"""

from __future__ import annotations

import argparse

from scenarios.base import request, require_ok
from small_house import SmallHouse, variable

HOUSE = SmallHouse("first-day")
SERVICES = tuple(HOUSE.house.services)

#: What an arr holds once somebody has used it, and does not on the first day.
EMPTY = {
    "radarr": ("movie", "rootfolder", "indexer", "downloadclient", "queue/details"),
    "sonarr": ("series", "rootfolder", "indexer", "downloadclient", "queue/details"),
}


def check() -> list[str]:
    """What is not as the first day leaves it, in words."""
    wrong = []
    for service, paths in EMPTY.items():
        headers = {"X-Api-Key": HOUSE.key_of(service)}
        for path in paths:
            url = f"{HOUSE.address(service)}/api/v3/{path}"
            status, body = request(url, headers=headers)
            require_ok(status, body, f"GET {url}")
            if body:
                wrong.append(f"{service} already has {len(body)} under {path}")
    status, body = request(f"{HOUSE.address('seerr')}/api/v1/settings/public")
    require_ok(status, body, "reading Seerr's public settings")
    if body.get("initialized"):
        wrong.append("Seerr is already set up")
    keys = {name: HOUSE.key_of(name) for name in SERVICES}
    if "test-key" in keys.values() or len(set(keys.values())) != len(keys):
        wrong.append("a key was chosen for a service instead of made by it")
    known = HOUSE.written()
    wrong.extend(
        f"{name}'s key is not the one written down"
        for name, key in keys.items()
        if known.get(variable(name)) != key
    )
    return wrong


def main() -> int:
    parser = argparse.ArgumentParser(description="The first day's house.")
    parser.add_argument("--check", action="store_true")
    if parser.parse_args().check:
        wrong = check()
        print("; ".join(wrong) or "nothing has been configured yet")
        return 1 if wrong else 0
    keys = HOUSE.wait_for_keys(SERVICES)
    HOUSE.write_down({variable(name): key for name, key in keys.items()})
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
