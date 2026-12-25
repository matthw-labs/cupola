"""Proxmox VE as somebody keeps it: see `homelab.py`, which this is a part of.

One node, `pve`, with two storages. Its virtual machines start from a system of
a few megabytes that carries the QEMU guest agent (`homelab/pve`), its
containers from Proxmox's own Alpine template. What a page of the app can be
about is here once: a machine that runs and one that does not, a template, a
snapshot, a backup and the job that makes it, a start that failed, users with
less than everything, a pool, firewall objects, a virtual network.

What this node cannot have, because its machine is a container: other nodes, so
no migration, replication or high availability; disks of its own, so no ZFS, LVM
or Ceph; a subscription; a certificate from an authority.
"""

from __future__ import annotations

import json
import ssl
import time
import urllib.error
import urllib.parse
import urllib.request
from typing import Any

import library_files
from scenarios.base import ScenarioError
from small_house import SmallHouse

VERSION = "9.3.1"
NODE = "pve"
TEMPLATE = "alpine-3."
DISK = "tank:import/homelab-guest.qcow2"

#: Every guest, and whether it runs.
GUESTS = {
    100: ("home-assistant", "running"),
    101: ("windows-lab", "stopped"),
    102: ("old-nas", "stopped"),
    200: ("dns", "running"),
    201: ("print-server", "stopped"),
    9000: ("linux-template", "stopped"),
}
BACKED_UP = (101, 200)
GONE = "old-nas-installer.iso"

#: The app's own account, and one that may only look.
OPERATOR = "cupola@pve"
VIEWER = "viewer@pve"


class Pve:
    def __init__(self, house: SmallHouse, password: str = "", token: str = "") -> None:
        self.address = f"{house.address('proxmox')}/api2/json"
        trusting = ssl._create_unverified_context()  # noqa: S323
        self.opener = urllib.request.build_opener(
            urllib.request.HTTPSHandler(context=trusting)
        )
        self.headers = {"Authorization": f"PVEAPIToken={token}"} if token else {}
        if password:
            who = {"username": "root@pam", "password": password}
            made = library_files.wait_for(
                "Proxmox taking root's password", lambda: self._sign_in(who), 120
            )
            self.headers = {
                "Cookie": f"PVEAuthCookie={made['ticket']}",
                "CSRFPreventionToken": made["CSRFPreventionToken"],
            }

    def _sign_in(self, who: dict[str, str]) -> Any:
        try:
            return self("POST", "/access/ticket", **who)
        except ScenarioError:
            return None

    def __call__(self, verb: str, path: str, /, **fields: Any) -> Any:
        return self._send(verb, path, fields)

    def upload_iso(self, node: str, name: str, content: bytes) -> None:
        """A file as a browser sends it: the fields first, the file last."""
        edge = "homelab-upload"
        head = (
            f'--{edge}\r\nContent-Disposition: form-data; name="content"\r\n\r\niso\r\n'
            f'--{edge}\r\nContent-Disposition: form-data; name="filename"; '
            f'filename="{name}"\r\nContent-Type: application/octet-stream\r\n\r\n'
        )
        self.run(
            "POST", f"{node}/storage/local/upload",
            sent=(f"multipart/form-data; boundary={edge}",
                  head.encode() + content + f"\r\n--{edge}--\r\n".encode()),
        )

    def _send(
        self, verb: str, path: str, fields: dict[str, Any],
        sent: tuple[str, bytes] | None = None,
    ) -> Any:
        body = urllib.parse.urlencode(
            {name.replace("_", "-") if name.startswith("import") else name: value
             for name, value in fields.items()}
        )
        url = f"{self.address}{path}"
        if verb in ("GET", "DELETE") and body:
            url, body = f"{url}?{body}", ""
        call = urllib.request.Request(
            url,
            data=body.encode() if verb in ("POST", "PUT") else None,
            method=verb,
            headers=self.headers,
        )
        if sent:
            call.data = sent[1]
            call.add_header("Content-Type", sent[0])
        try:
            with self.opener.open(call, timeout=60) as response:
                return json.loads(response.read())["data"]
        except urllib.error.HTTPError as error:
            said = error.read().decode(errors="replace")[:400]
            raise ScenarioError(
                f"Proxmox: {verb} {path} answered {error.code} {error.reason} {said}"
            ) from error
        except (urllib.error.URLError, TimeoutError, OSError) as error:
            raise ScenarioError(f"Proxmox: {verb} {path}: {error}") from error

    def run(
        self, verb: str, path: str, /, *, fails: bool = False,
        sent: tuple[str, bytes] | None = None, **fields: Any,
    ) -> None:
        """A command that answers with a task, followed to its end."""
        task = self._send(verb, path, fields, sent)
        if not str(task).startswith("UPID:"):
            return
        where = f"/nodes/{NODE}/tasks/{urllib.parse.quote(task, safe='')}"
        ended = library_files.wait_for(
            f"Proxmox's {path}",
            lambda: (now := self("GET", f"{where}/status"))["status"] == "stopped" and now,
            180,
        )
        went_well = ended["exitstatus"] == "OK" or ended["exitstatus"].startswith("WARNINGS")
        if went_well == fails:
            log = [row["t"] for row in self("GET", f"{where}/log")][-4:]
            raise ScenarioError(f"Proxmox's {path} ended {ended['exitstatus']}: {log}")


def make(house: SmallHouse, password: str) -> dict[str, str]:
    pve = Pve(house, password=password)
    node = f"/nodes/{NODE}"
    library_files.wait_for(
        "the node online",
        lambda: any(row.get("status") == "online" for row in pve("GET", "/nodes")),
        90,
    )
    make_storages(pve)
    make_guests(pve, node)
    make_backups(pve, node)
    make_household(pve)
    tokens = make_accounts(pve)
    return tokens


def make_storages(pve: Pve) -> None:
    pve("PUT", "/storage/local", content="iso,vztmpl,backup,snippets")
    pve(
        "POST", "/storage", storage="tank", type="dir", path="/srv/tank",
        content="images,rootdir,import", preallocation="off",
    )


def make_guests(pve: Pve, node: str) -> None:
    disk = {"scsihw": "virtio-scsi-single", "ostype": "l26", "cores": 1}
    pve.run(
        "POST", f"{node}/qemu", vmid=9000, name=GUESTS[9000][0], memory=192,
        agent="enabled=1", scsi0=f"tank:0,import-from={DISK}",
        net0="virtio,bridge=vmbr0", serial0="socket", boot="order=scsi0",
        description="What the others are cloned from.", **disk,
    )
    # The second is a copy of its own, the third still leans on the template.
    pve.run("POST", f"{node}/qemu/9000/clone", newid=100, name=GUESTS[100][0], full=1)
    pve.run("POST", f"{node}/qemu/9000/template")
    pve.run("POST", f"{node}/qemu/9000/clone", newid=102, name=GUESTS[102][0], full=0)
    pve(
        "PUT", f"{node}/qemu/100/config", tags="home;important", onboot=1,
        startup="order=1,up=5", protection=1,
        description="Lights, heating and the front door.\n\n**Do not** stop it at night.",
    )
    pve.run(
        "POST", f"{node}/qemu", vmid=101, name=GUESTS[101][0], memory=4096,
        cores=2, sockets=1, ostype="win11", scsihw="virtio-scsi-single",
        bios="ovmf", efidisk0="tank:1,efitype=4m,pre-enrolled-keys=1",
        scsi0="tank:32,format=qcow2,discard=on", ide2="none,media=cdrom",
        net0="e1000,bridge=vmbr0,firewall=1", tags="lab",
    )
    pve.run(
        "POST", f"{node}/qemu/100/snapshot", snapname="before-upgrade",
        description="The day before the new release",
    )
    pve.run("POST", f"{node}/qemu/100/status/start")

    template = make_template(pve, node)
    for vmid, memory in ((200, 128), (201, 256)):
        pve.run(
            "POST", f"{node}/lxc", vmid=vmid, hostname=GUESTS[vmid][0],
            ostemplate=template, rootfs="tank:0.125", memory=memory, swap=0,
            cores=1, unprivileged=1, password="cupola-lab-pass",
            net0=f"name=eth0,bridge=vmbr0,ip=10.88.0.{vmid}/24,gw=10.88.0.1",
        )
    pve("PUT", f"{node}/lxc/200/config", tags="home", onboot=1)
    pve.run("POST", f"{node}/lxc/200/status/start")

    # The disc it was installed from, deleted since to make room: the start that
    # fails for it stays in the list of what happened.
    pve.upload_iso(node, GONE, b"not much of a disc" * 1024)
    pve("PUT", f"{node}/qemu/102/config", ide2=f"local:iso/{GONE},media=cdrom")
    pve.run("DELETE", f"{node}/storage/local/content/local:iso%2F{GONE}")
    pve.run("POST", f"{node}/qemu/102/status/start", fails=True)


def make_template(pve: Pve, node: str) -> str:
    """Alpine, by Proxmox's own list, which also checks what it downloads."""
    offered = [
        row["template"]
        for row in pve("GET", f"{node}/aplinfo")
        if row["template"].startswith(TEMPLATE) and "_amd64." in row["template"]
    ]
    name = max(offered, key=lambda text: [int(n) for n in text.split("-")[1].split(".")])
    pve.run("POST", f"{node}/aplinfo", storage="local", template=name)
    return f"local:vztmpl/{name}"


def make_backups(pve: Pve, node: str) -> None:
    for vmid in BACKED_UP:
        pve.run(
            "POST", f"{node}/vzdump", vmid=vmid, storage="local", compress="zstd",
            mode="snapshot" if vmid == 101 else "suspend",
            **{"notes-template": "{{guestname}}, by hand"},
        )
    pve(
        "POST", "/cluster/backup", id="nightly", schedule="02:30", storage="local",
        all=1, mode="snapshot", compress="zstd", enabled=1, comment="Every night",
        **{"prune-backups": "keep-last=3,keep-weekly=2"},
    )


def make_household(pve: Pve) -> None:
    """What belongs to the datacenter: one of each thing it keeps lists of."""
    pve("POST", "/pools", poolid="household", comment="What the house needs")
    pve("PUT", "/pools", poolid="household", vms="100,200", storage="tank")
    firewall = "/cluster/firewall"
    pve("POST", f"{firewall}/aliases", name="router", cidr="10.88.0.1")
    pve("POST", f"{firewall}/ipset", name="trusted", comment="The house's machines")
    pve("POST", f"{firewall}/ipset/trusted", cidr="10.88.0.0/24")
    pve("POST", f"{firewall}/groups", group="web", comment="Whoever has a page")
    pve(
        "POST", f"{firewall}/groups/web", type="in", action="ACCEPT", macro="HTTPS",
        enable=1, comment="From everywhere",
    )
    # The rules of a guest whose firewall is on. The datacenter's stays off: it
    # would close the ports of the Docker host, which is this same machine.
    pve("PUT", f"/nodes/{NODE}/qemu/101/firewall/options", enable=1)
    pve(
        "POST", f"/nodes/{NODE}/qemu/101/firewall/rules", type="in", action="ACCEPT",
        macro="RDP", source="+trusted", enable=1,
    )
    pve("POST", "/cluster/sdn/zones", type="simple", zone="lab")
    pve("POST", "/cluster/sdn/vnets", vnet="labnet", zone="lab", alias="Experiments")
    pve(
        "POST", "/cluster/notifications/endpoints/gotify", name="phone",
        server="http://gotify.example.test", token="not-a-token",
    )
    pve(
        "POST", "/cluster/notifications/matchers", name="failures", target="phone",
        **{"match-severity": "error"},
    )
    pve(
        "POST", "/cluster/metrics/server/graphite", type="graphite", port=2003,
        server="10.88.0.1", disable=1,
    )
    pve(
        "POST", "/cluster/mapping/dir", id="media",
        map=f"node={NODE},path=/srv/tank",
    )


def make_accounts(pve: Pve) -> dict[str, str]:
    pve("POST", "/access/groups", groupid="family", comment="Who lives here")
    given = {}
    for who, role, name in (
        (OPERATOR, "Administrator", "PROXMOX"),
        (VIEWER, "PVEAuditor", "PROXMOX_VIEWER"),
    ):
        pve("POST", "/access/users", userid=who, groups="family", enable=1)
        pve("PUT", "/access/acl", path="/", users=who, roles=role)
        token = pve("POST", f"/access/users/{who}/token/app", privsep=0)
        given[f"CUPOLA_TESTLAB_{name}_USERNAME"] = token["full-tokenid"]
        given[f"CUPOLA_TESTLAB_{name}_PASSWORD"] = token["value"]
    return given


def check(house: SmallHouse, known: dict[str, str]) -> list[str]:
    pve = Pve(
        house,
        token="{CUPOLA_TESTLAB_PROXMOX_USERNAME}={CUPOLA_TESTLAB_PROXMOX_PASSWORD}".format(
            **known
        ),
    )
    version = pve("GET", "/version")["version"]
    wrong = [] if version == VERSION else [f"Proxmox is {version}, not {VERSION}"]

    def guests() -> dict[int, tuple[str, str]]:
        return {
            row["vmid"]: (row.get("name", ""), row["status"])
            for row in pve("GET", "/cluster/resources", type="vm")
        }

    # The ones that start with the node take a moment after it.
    deadline = time.monotonic() + 45
    while (found := guests()) != GUESTS and time.monotonic() < deadline:
        time.sleep(3)
    wrong += [
        f"Proxmox has guest {vmid} as {found.get(vmid, 'nothing')}, not {expected}"
        for vmid, expected in GUESTS.items()
        if found.get(vmid) != expected
    ]
    kept = pve("GET", f"/nodes/{NODE}/storage/local/content", content="backup")
    if sorted({row["vmid"] for row in kept}) != sorted(BACKED_UP):
        wrong.append(f"Proxmox keeps {len(kept)} backups, not one of {BACKED_UP}")
    try:
        library_files.wait_for(
            "the guest agent",
            lambda: _agent_answers(pve),
            45,
        )
    except Exception as error:  # noqa: BLE001 - said, whatever it is
        wrong.append(str(error))
    return wrong


def _agent_answers(pve: Pve) -> bool:
    try:
        pve("GET", f"/nodes/{NODE}/qemu/100/agent/get-osinfo")
    except ScenarioError:
        return False
    return True
