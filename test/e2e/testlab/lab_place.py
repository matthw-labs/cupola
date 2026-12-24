"""Where the lab runs, and where the app finds it.

The lab started as a stack on the Mac that ran the app, so every address was
the loopback. It can now run on another machine too, and three questions that
had one answer have three:

* **Where do the lab's own scripts read a service?** Always on the loopback of
  the machine the containers run on. The scripts run beside the containers, so
  the addresses they spell stay `127.0.0.1`, and nothing here changes them.
* **Which interface do the ports listen on?** `CUPOLA_TESTLAB_BIND`. The
  loopback by default: a lab on somebody's Mac is nobody else's. A machine that
  is only the lab sets `0.0.0.0`, and the loopback keeps answering there.
* **What address is the app given?** `CUPOLA_TESTLAB_HOST`, and
  `CUPOLA_TESTLAB_AWAY_HOST` for the road away from home. A real address
  matters: the app treats the loopback as home and asks no local network
  permission for it, so a whole family of defects cannot happen on it.

The lab's credentials are weak on purpose and its Docker in Docker is
privileged: a lab that listens beyond its own loopback belongs on a private
network, never behind a public reverse proxy.
"""

from __future__ import annotations

import os

LOOPBACK = "127.0.0.1"

#: The interface the lab's processes and its published ports listen on.
BIND = os.environ.get("CUPOLA_TESTLAB_BIND", "").strip() or LOOPBACK

#: The address the app reaches the lab at.
APP_HOST = os.environ.get("CUPOLA_TESTLAB_HOST", "").strip() or LOOPBACK

#: The address the app reaches the lab at away from home.
AWAY_HOST = os.environ.get("CUPOLA_TESTLAB_AWAY_HOST", "").strip() or APP_HOST

#: The address the app reaches a small house at (see `houses.py`), when the lab's
#: machine has one for it.
HOUSE_HOST = os.environ.get("CUPOLA_TESTLAB_HOUSE_HOST", "").strip()

#: The Docker context the lab may use. The check exists so that a lab never
#: starts on a Docker that belongs to something else; a machine that is only
#: the lab names its own.
DOCKER_CONTEXT = (
    os.environ.get("CUPOLA_TESTLAB_DOCKER_CONTEXT", "").strip() or "orbstack"
)

#: A world exported beforehand, for a machine with no Dart. Empty: export it
#: from the checkout, which is what a Mac does.
WORLD_FILE = os.environ.get("CUPOLA_TESTLAB_WORLD", "").strip()
