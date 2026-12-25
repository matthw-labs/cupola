#!/usr/bin/env python3
"""The homelab: Proxmox VE, a Docker host under four managers, and Deluge.

The house of somebody who runs their own machines. Every service of
`compose/homelab.yml` and `homelab/managers/compose.yaml` is the real one, set
up here through its own API as its first page would.

* **Docker.** Portainer, Dockhand, Komodo and Arcane (both of its series) run on
  the host they manage, so each lists itself and the others. Each has made the
  stacks [MADE_BY] names, in the states a person meets: running, stopped, half
  up, never deployed, taken down, and one with an update waiting. `proxy` and
  `archive` were started by hand, so all of them only find them. Each also knows a second host,
  `garage`, that is switched off.
* **Deluge.** A torrent that seeds, one that comes down slowly from the only
  peer there is, one stopped before it began and one whose folder it may not
  write in.
* **Proxmox.** See `homelab_pve.py`.

    python3 test/e2e/testlab/testlab.py --house homelab build-house
    python3 test/e2e/testlab/homelab.py --check   # what the doctor runs
"""

from __future__ import annotations

import argparse
import contextlib
import hashlib
import http.server
import json
import secrets
import ssl
import threading
import urllib.request
from collections.abc import Callable, Iterator
from typing import Any

import homelab_deluge
import homelab_pve
import library_files
import testlab
from scenarios.base import ScenarioError, request, require_ok
from small_house import SmallHouse, variable

HOUSE = SmallHouse("homelab")
STACKS = testlab.TESTLAB_DIR / "homelab" / "stacks"

#: The administrator of every manager, and of Proxmox.
PASSWORD = "cupola-lab-pass"
PORTAINER_SETUP = "cupola-lab-setup"
ARCANE_KEY = "arc_cupolalabcupolalabcupolalabcupola"

VERSIONS = {
    "portainer": "2.45.6",
    "dockhand": "1.0.62",
    "komodo": "2.4.0",
    "arcane": "v3.5.0",
    "arcane-2": "v2.17.3",
}

#: Who made each stack, and how it is found: `settle.sh` reads the second.
MADE_BY = {
    "portainer": {"paperless": "up", "wiki": "down"},
    "dockhand": {"photos": "up", "recipes": "up"},
    "komodo": {"monitoring": "up", "notes": "down"},
    "arcane": {"finance": "up", "games": "down"},
    "arcane-2": {"budget": "up"},
}
BY_HAND = {"proxy": "up", "archive": "stopped"}

#: The host that is switched off. It answers while the managers are told of it,
#: which Portainer insists on, and never again.
GARAGE = ("10.87.1.1", 2399)

#: Komodo's and Arcane's word for their own host, and Docker's answer to each.
HOST = "docker-host"


def compose_of(stack: str) -> str:
    return (STACKS / f"{stack}.yaml").read_text(encoding="utf-8")


def wait_for(what: str, probe: Callable[[], Any], seconds: float = 90) -> Any:
    return library_files.wait_for(what, probe, seconds)


class Api:
    """One service's API: its address, and what every call to it carries."""

    def __init__(self, service: str, **headers: str) -> None:
        self.service = service
        self.address = HOUSE.address(service)
        self.headers = headers
        # The two that speak TLS made their own certificate.
        trusting = ssl._create_unverified_context()  # noqa: S323
        self.opener = urllib.request.build_opener(
            urllib.request.HTTPSHandler(context=trusting),
            urllib.request.HTTPCookieProcessor(),
        )

    def ask(self, method: str, path: str, payload: Any = None, **headers: str) -> Any:
        status, body = request(
            f"{self.address}{path}",
            method=method,
            payload=payload,
            headers={**self.headers, **headers},
            opener=self.opener,
            timeout=120,
        )
        require_ok(status, body, f"{self.service}: {method} {path}")
        return body

    def get(self, path: str) -> Any:
        return self.ask("GET", path)

    def post(self, path: str, payload: Any = None) -> Any:
        return self.ask("POST", path, {} if payload is None else payload)

    def form(self, path: str, fields: dict[str, Any]) -> Any:
        boundary = secrets.token_hex(16)
        body = "".join(
            f'--{boundary}\r\nContent-Disposition: form-data; name="{name}"'
            f"\r\n\r\n{value}\r\n"
            for name, value in fields.items()
        )
        kind = {"Content-Type": f"multipart/form-data; boundary={boundary}"}
        return self.ask(
            "POST", path, f"{body}--{boundary}--\r\n".encode(), **kind
        )

    def answers(self, path: str) -> None:
        def probe() -> bool:
            try:
                self.get(path)
            except ScenarioError:
                return False
            return True

        wait_for(f"{self.service} answering", probe)


@contextlib.contextmanager
def garage() -> Iterator[None]:
    """A Docker host that is on for as long as it is being told about."""
    answers = {
        "_ping": "OK",
        "version": {"Version": "29.0.0", "ApiVersion": "1.51", "Os": "linux"},
        "info": {"ID": "garage", "Name": "garage", "OSType": "linux"},
        "volumes": {"Volumes": []},
    }

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self) -> None:  # noqa: N802 - the HTTP verb is the name
            last = self.path.split("?")[0].rstrip("/").split("/")[-1]
            answer = answers.get(last, [])
            body = (answer if isinstance(answer, str) else json.dumps(answer)).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Api-Version", "1.51")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)

        do_HEAD = do_GET  # noqa: N815

        def log_message(self, *_: Any) -> None: ...

    server = http.server.ThreadingHTTPServer(GARAGE, Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        yield
    finally:
        server.shutdown()
        server.server_close()


# --------------------------------------------------------------- the managers


def make_portainer() -> dict[str, str]:
    api = Api("portainer")
    api.answers("/api/system/status")
    who = {"Username": "admin", "Password": PASSWORD}
    api.ask("POST", "/api/users/admin/init", who, **{"X-Setup-Token": PORTAINER_SETUP})
    api.headers = {"Authorization": f"Bearer {api.post('/api/auth', who)['jwt']}"}
    here = api.form("/api/endpoints", {"Name": HOST, "EndpointCreationType": 1})["Id"]
    away = api.form(
        "/api/endpoints",
        {
            "Name": "garage",
            "EndpointCreationType": 1,
            "URL": f"tcp://{GARAGE[0]}:{GARAGE[1]}",
        },
    )["Id"]
    for name, should in MADE_BY["portainer"].items():
        stack = api.post(
            f"/api/stacks/create/standalone/string?endpointId={here}",
            {"name": name, "stackFileContent": compose_of(name), "env": []},
        )["Id"]
        # It answers before it has deployed, and stops only what it has.
        wait_for(
            f"Portainer deploying {name}",
            lambda stack=stack: api.get(f"/api/stacks/{stack}")["Status"] == 1,
        )
        if should == "down":
            # Its own stop takes the containers away, as `docker compose down`.
            api.post(f"/api/stacks/{stack}/stop?endpointId={here}")
    made = {"description": "Cupola", "password": PASSWORD}
    key = api.post("/api/users/1/tokens", made)["rawAPIKey"]
    return {variable("portainer"): key, "_away": str(away)}


def portainer_misses_the_garage(key: str, away: str) -> None:
    """Portainer looks at its hosts now and then: it looks now."""
    api = Api("portainer", **{"X-API-Key": key})
    with contextlib.suppress(ScenarioError):
        api.post(f"/api/endpoints/{away}/snapshot")
    wait_for(
        "Portainer missing the garage",
        lambda: {row["Name"]: row["Status"] for row in api.get("/api/endpoints")}
        == {HOST: 1, "garage": 2},
    )


def make_dockhand() -> dict[str, str]:
    api = Api("dockhand")
    api.answers("/api/auth/session")
    who = {"username": "admin", "password": PASSWORD}
    # Without a user it is open to whoever reaches it, and gives no token.
    api.post("/api/users", {**who, "email": "admin@example.test", "isAdmin": True})
    api.ask("PUT", "/api/auth/settings", {"authEnabled": True})
    api.post("/api/auth/login", who)
    here = api.post(
        "/api/environments",
        {"name": HOST, "connectionType": "socket", "socketPath": "/var/run/docker.sock"},
    )["id"]
    api.post(
        "/api/environments",
        {"name": "garage", "connectionType": "direct", "protocol": "http",
         "host": GARAGE[0], "port": GARAGE[1]},
    )
    for name in MADE_BY["dockhand"]:
        answer = api.post(
            f"/api/stacks?env={here}",
            {"name": name, "compose": compose_of(name), "start": True},
        )
        if not answer.get("success"):
            raise ScenarioError(f"Dockhand did not start {name}: {answer}")
    made = api.post("/api/auth/tokens", {"name": "Cupola", "password": PASSWORD})
    return {variable("dockhand"): made["token"]}


def make_komodo() -> dict[str, str]:
    api = Api("komodo")
    api.answers("/version")
    who = {"username": "admin", "password": PASSWORD}
    signed_in = wait_for("Komodo's administrator", lambda: _komodo_sign_in(api, who))
    api.headers = {"Authorization": signed_in}
    server = wait_for(
        "Komodo reaching its own host",
        lambda: next(
            (
                row["id"]
                for row in api.post("/read/ListServers")
                if row["name"] == HOST and row["info"]["state"] == "Ok"
            ),
            None,
        ),
    )
    api.post(
        "/write/CreateServer",
        {
            "name": "garage",
            "config": {"address": f"https://{GARAGE[0]}:8120", "enabled": True},
        },
    )
    for name, should in MADE_BY["komodo"].items():
        config = {"server_id": server, "file_contents": compose_of(name)}
        api.post("/write/CreateStack", {"name": name, "config": config})
        if should == "up":
            api.post("/execute/DeployStack", {"stack": name})
    pair = api.post("/auth/manage/CreateApiKey", {"name": "Cupola", "expires": 0})
    return {
        "CUPOLA_TESTLAB_KOMODO_USERNAME": pair["key"],
        "CUPOLA_TESTLAB_KOMODO_PASSWORD": pair["secret"],
    }


def _komodo_sign_in(api: Api, who: dict[str, str]) -> str:
    try:
        return api.post("/auth/login/LoginLocalUser", who)["data"]["jwt"]
    except ScenarioError:
        return ""


#: How each of Arcane's series says the same three things.
ARCANE = {
    "arcane": ("agents", "/api/app/version", "deploy?action=up", "?action=down"),
    "arcane-2": ("environments", "/api/app-version", "up", "/down"),
}


def make_arcane(service: str) -> dict[str, str]:
    hosts, version, up, down = ARCANE[service]
    api = Api(service, **{"X-API-Key": ARCANE_KEY})
    api.answers(version)
    projects = f"/api/{hosts}/0/projects"
    for name, should in MADE_BY[service].items():
        project = api.form(
            projects,
            {
                "project": json.dumps({"name": name, "composeContent": compose_of(name)}),
                "manifest": "{}",
            },
        )["data"]["id"]
        # Both answer 200 at once, and how it went is their last line.
        said = str(api.post(f"{projects}/{project}/{up}"))
        if '"done":true' not in said:
            raise ScenarioError(f"{service} did not deploy {name}: {said[-300:]}")
        if should == "down":
            api.post(f"{projects}/{project}{down}")
    away = {"name": "garage", "apiUrl": f"http://{GARAGE[0]}:{GARAGE[1]}", "enabled": True}
    if service == "arcane":
        away.update({"id": "", "status": "offline"})
    api.post(f"/api/{hosts}", away)
    return {variable(service.replace("-", "_")): ARCANE_KEY}


def settle() -> None:
    """Tells the Docker host how it should be found, and makes it so once."""
    household = {name: should for made in MADE_BY.values() for name, should in made.items()}
    household.update(BY_HAND)
    (HOUSE.state / "docker" / "household").write_text(
        "".join(f"{name} {should}\n" for name, should in household.items()),
        encoding="utf-8",
    )
    testlab.run(
        testlab.compose_command(
            "exec", "-T", "docker", "sh", "/homelab/docker/settle.sh"
        ),
        capture=True,
        timeout=300,
    )


def fingerprint(service: str) -> str:
    """The certificate [service] made for itself, as the app pins it."""
    port = HOUSE.house.services[service]
    pem = ssl.get_server_certificate((HOUSE.house.address, port))
    return hashlib.sha256(ssl.PEM_cert_to_DER_cert(pem)).hexdigest()


# -------------------------------------------------------------- the whole house


def make() -> None:
    written: dict[str, str] = {}
    with garage():
        for name, maker in {
            "Portainer": make_portainer,
            "Dockhand": make_dockhand,
            "Komodo": make_komodo,
            "Arcane 3": lambda: make_arcane("arcane"),
            "Arcane 2": lambda: make_arcane("arcane-2"),
        }.items():
            written.update(maker())
            print(f"[testlab] homelab: {name} has its hosts and its stacks", flush=True)
    portainer_misses_the_garage(written[variable("portainer")], written.pop("_away"))
    settle()
    written.update(homelab_deluge.make(HOUSE))
    print("[testlab] homelab: Deluge has its torrents", flush=True)
    written.update(homelab_pve.make(HOUSE, PASSWORD))
    print("[testlab] homelab: Proxmox has its guests", flush=True)
    for service in HOUSE.house.secure:
        written[f"CUPOLA_TESTLAB_{service.upper()}_CERT_FINGERPRINT"] = fingerprint(service)
    HOUSE.write_down(written)


def containers(known: dict[str, str]) -> dict[str, list[str]]:
    """The state of every container, by its Compose project."""
    api = Api("portainer", **{"X-API-Key": known[variable("portainer")]})
    here = next(row["Id"] for row in api.get("/api/endpoints") if row["Name"] == HOST)
    found: dict[str, list[str]] = {}
    for row in api.get(f"/api/endpoints/{here}/docker/containers/json?all=1"):
        project = row["Labels"].get("com.docker.compose.project", "")
        found.setdefault(project, []).append(row["State"])
    return found


def check() -> list[str]:
    """What is not as this house should be, in words."""
    known = HOUSE.written()
    versions = {
        "portainer": Api("portainer").get("/api/system/status")["Version"],
        "dockhand": next(
            row["version"]
            for row in Api("dockhand").get("/api/changelog")
            if not row.get("comingSoon")
        ),
        "komodo": str(Api("komodo").get("/version")),
        **{
            name: Api(name).get(version)["currentVersion"]
            for name, (_, version, _, _) in ARCANE.items()
        },
    }
    wrong = [
        f"{name} is {versions[name]}, not {expected}"
        for name, expected in VERSIONS.items()
        if versions[name] != expected
    ]
    found = containers(known)
    for name, should in {**BY_HAND, **{k: v for m in MADE_BY.values() for k, v in m.items()}}.items():
        states = found.get(name, [])
        fine = {
            "up": "running" in states,
            "stopped": bool(states) and "running" not in states,
            "down": not states,
        }[should]
        if not fine:
            wrong.append(f"{name} should be {should} and is {states or 'nowhere'}")
    return wrong + homelab_deluge.check(HOUSE) + homelab_pve.check(HOUSE, known)


def main() -> int:
    parser = argparse.ArgumentParser(description="The homelab.")
    parser.add_argument("--check", action="store_true")
    if parser.parse_args().check:
        wrong = check()
        print("; ".join(wrong) or "Proxmox, four managers and Deluge, lived in")
        return 1 if wrong else 0
    make()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
