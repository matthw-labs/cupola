# The lab on its own machine

The testlab can run on a Linux machine instead of the Mac that builds the app.
The Mac stops paying for it, several people or agents can share it, and the app
reaches it at a real address: the loopback counts as home and asks for no local
network permission, so on it that whole side of the app is never exercised.

What it takes, measured on a four-core Intel N150 with a virtual machine of 3
cores and 6 GB: 24 containers in 3 to 3.5 GB of memory, about 15 GB of disk,
seven minutes to build from nothing once the images are there, a minute and a
half to go back to the snapshot, a sixth of one core when nobody uses it.

**Keep it on a private network.** Its keys are weak on purpose, its Docker in
Docker is privileged and its ports listen on every interface. It belongs on a
home network or a tailnet, in a machine that holds nothing else, never behind a
public reverse proxy.

A virtual machine is the safe choice. Docker inside an unprivileged LXC
container depends on the host's AppArmor and container versions, and on some
hosts it does not start at all.

## Making it

A Debian or Ubuntu machine, x86-64 or arm64, with a user whose uid is 1000 and:

```bash
sudo apt install docker.io docker-compose-v2 docker-buildx python3-venv ffmpeg openssl curl
```

From the Mac, with the address the app will be given:

```bash
test/e2e/testlab/server/package.sh > testlab.tgz
scp testlab.tgz test/e2e/testlab/server/lab.sh lab@<address>:
ssh lab@<address> 'sudo CUPOLA_TESTLAB_HOST=<address> ./lab.sh install < testlab.tgz'
ssh lab@<address> 'sudo /opt/cupola-testlab/repo/test/e2e/testlab/server/lab.sh build'
ssh lab@<address> 'sudo systemctl enable --now cupola-testlab'
```

`build` ends with the doctor and takes the `golden` snapshot only when the
doctor is satisfied: a lab that is up but half seeded is never the one everybody
goes back to.

`/opt/cupola-testlab/settings.env` holds the two addresses:
`CUPOLA_TESTLAB_HOST`, and `CUPOLA_TESTLAB_AWAY_HOST` for the road away from
home (a tailnet address, for instance; without it both roads share one).

### The road away, on a tailnet

Give the machine a tag, so that it answers whoever calls it and calls nobody. A
tag alone does not do that: under the default rule (`"src": ["*"]`) a tagged
machine still reaches the whole tailnet. In the access controls, define the tag
and let only people's own devices start a connection:

```json
"tagOwners": { "tag:testlab": ["autogroup:admin"] },
"grants": [{ "src": ["autogroup:member"], "dst": ["*"], "ip": ["*"] }]
```

Machines with another tag need a grant of their own after that. Then, on the lab:

```bash
sudo tailscale up --hostname=cupola-testlab --advertise-tags=tag:testlab --accept-dns=false
```

Put the address it was given in `CUPOLA_TESTLAB_AWAY_HOST`, restart the service,
and run `journeys away`: the app leaves home, reads Radarr on the other road and
comes back. The app's own phone has to be on the tailnet too (a simulator and an
emulator use the Mac's).

## Using it from the Mac

Once per machine, with the control token the build generated:

```bash
ssh lab@<address> 'sudo grep -oP "(?<=CONTROL_TOKEN=).*" /opt/cupola-testlab/repo/.ai/testlab/state/credentials.env' |
  python3 test/e2e/testlab/testlab.py connect http://<address>:8799
```

From then on `testlab.py` talks to that lab from every worktree, with the
commands it always had; `--local` means the lab of this machine, and
`disconnect` forgets the other one.

```bash
python3 test/e2e/testlab/testlab.py lease take anna --minutes 60 --why "requests"
python3 test/e2e/testlab/testlab.py scenario apply queue-paused
python3 test/e2e/testlab/testlab.py app-config P1 --apply ios-simulator
python3 test/e2e/testlab/testlab.py lease release
python3 test/e2e/testlab/testlab.py journeys seerr_requests
python3 test/e2e/testlab/testlab.py e2e transport
```

A shared lab is taken before it is changed. One holder at a time, for eight
hours at most; when the lease is given back or runs out, the lab returns to
`golden` by itself, so nobody inherits what somebody else left. A holder may take
snapshots of any other name; `golden` is made only by `build`, on the lab's own
machine. `lease take
--wait 300` waits its turn. `journeys` and `e2e` take a lease for the run
when this checkout holds none. Reading (`status`, `doctor`, `lease status`) asks for
nothing. The services cannot check a lease, so point an app at the lab only
while you hold it.

Ubuntu installs its security updates by itself, soon after the machine is on.
`install` leaves that alone and only keeps it from restarting the lab and
Docker's runtime under a run: they take the new libraries at the machine's next
start. A lab that stays on for weeks wants a restart now and then.

## The small houses

`build` also makes the small houses (`testlab.py houses` lists them; what they
are for is in `test/e2e/README.md`), and `build --house <name>` makes one of them
again, always from nothing, in under a minute. `homelab` takes five, and the first
time as long as its images take to come: Proxmox is installed from its own
repository.

They answer at a second address. At every start the service asks the router for
it, through a second network link with a hardware address of its own, and leads
all of it to the house that is up: so a beginner's Radarr is at port 7878 while
the big house's is at port 7878 too. The address is in
`/opt/cupola-testlab/house.env`. Where the router gives none, set
`CUPOLA_TESTLAB_HOUSE_HOST` in `settings.env` to an address of this machine's.
Without either the big house works as before, and only the small ones are out of
the app's reach.

A small house wants from 400 MB (`first-day`) to about 2 GB (`homelab`) while it
is up, and nothing while it is not. `homelab` runs virtual machines: in a virtual
machine of its own, the lab needs nested virtualization (`/dev/kvm`).

## New code on the lab

`install` with a new package replaces the code, rebuilds the images made from it
and keeps the state; `systemctl restart cupola-testlab` picks it up. When the
seed changed, `build --reset` throws the state away and starts from nothing: it
is also the only proof that the seed makes the whole lab. The credentials are
new after it, so every Mac connects again.
