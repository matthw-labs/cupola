#!/usr/bin/env bash

# The lab on a Linux machine that is only the lab. Run as root, on that machine:
#
#   lab.sh install < package.tgz   put the code there, and the settings it needs
#   lab.sh build [--reset]         to a seeded lab and its snapshot; --reset
#                                  throws the state away and starts from nothing
#   lab.sh serve                   the shared control plane (the service runs it)
#   lab.sh run <command...>        any testlab.py command
#
# README.md in this folder says how to make the machine and the package.
#
# Two things differ from a Mac under OrbStack, and both live here:
#
# * Ownership. Containers write their state as several users, and Linux keeps
#   every one of them. The lab's scripts run as one plain user who may read and
#   replace all of it, so a snapshot copies everything and what it restores
#   belongs to the user the arrs run as.
# * No Dart. The world is exported on the machine that makes the package.

set -euo pipefail

BASE="${CUPOLA_TESTLAB_BASE:-/opt/cupola-testlab}"
REPO="$BASE/repo"
SETTINGS="$BASE/settings.env"
LAB_UID=1000

# settings.env holds CUPOLA_TESTLAB_HOST (the address the app is given) and,
# when there is one, CUPOLA_TESTLAB_AWAY_HOST.
load_settings() {
  [[ -f "$SETTINGS" ]] || { printf 'Missing %s: run install first\n' "$SETTINGS" >&2; exit 1; }
  set -a
  # shellcheck disable=SC1090
  . "$SETTINGS"
  CUPOLA_TESTLAB_BIND="${CUPOLA_TESTLAB_BIND:-0.0.0.0}"
  CUPOLA_TESTLAB_DOCKER_CONTEXT=default
  CUPOLA_TESTLAB_WORLD="$REPO/world.json"
  set +a
}

# The command that turns the ones after it into the lab's user.
lab_user() {
  local caps=+dac_override,+dac_read_search,+fowner
  LAB_USER=(setpriv --reuid="$LAB_UID" --regid="$LAB_UID"
    --groups="$LAB_UID,$(getent group docker | cut -d: -f3)"
    --inh-caps="$caps" --ambient-caps="$caps"
    env HOME="$BASE/home" PATH="$BASE/venv/bin:/usr/local/bin:/usr/bin:/bin")
}

as_lab() {
  lab_user
  cd "$REPO"
  "${LAB_USER[@]}" "$@"
}

testlab() { as_lab python3 test/e2e/testlab/testlab.py "$@"; }

install_lab() {
  mkdir -p "$REPO" "$BASE/home"
  # A new package replaces the code and never the lab's state, which is under
  # .ai and in no package.
  find "$REPO" -mindepth 1 -maxdepth 1 ! -name .ai -exec rm -rf {} +
  tar -xzf - -C "$REPO"
  if [[ ! -f "$SETTINGS" ]]; then
    printf 'CUPOLA_TESTLAB_HOST=%s\n' "${CUPOLA_TESTLAB_HOST:?the address the app will be given}" >"$SETTINGS"
  fi
  if [[ ! -x "$BASE/venv/bin/python3" ]]; then
    python3 -m venv "$BASE/venv"
    "$BASE/venv/bin/pip" -q install 'websockets>=13,<16'
  fi
  chown -R "$LAB_UID:$LAB_UID" "$REPO" "$BASE/home"
  cat >/etc/systemd/system/cupola-testlab.service <<UNIT
[Unit]
Description=Cupola testlab
After=docker.service network-online.target
Requires=docker.service
Wants=network-online.target

[Service]
ExecStartPre=$BASE/repo/test/e2e/testlab/server/lab.sh run up
ExecStart=$BASE/repo/test/e2e/testlab/server/lab.sh serve
Restart=on-failure
RestartSec=20
TimeoutStartSec=900
# Asked to stop, the control plane finishes the change it is on: a reset cut in
# half leaves containers half restored. The edge, the gateway and the Usenet
# server are its children, and outlive it for the run that uses them.
KillMode=process
TimeoutStopSec=400

[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  load_settings
  build_images
}

pull_images() {
  # The registries refuse too many downloads at once: four at a time, and
  # again from where it stopped.
  local attempt
  for attempt in 1 2 3 4 5 6; do
    as_lab env COMPOSE_PARALLEL_LIMIT=4 docker compose -f docker-compose.testlab.yml \
      --profile '*' pull --ignore-buildable -q && return 0
    printf 'Attempt %s did not finish; again in ten seconds\n' "$attempt" >&2
    sleep 10
  done
  return 1
}

# The simulators, the indexer and the forge are built from the code: `up` keeps
# the image it finds, so new code needs this to be the one that runs.
build_images() {
  as_lab docker compose -f docker-compose.testlab.yml --profile '*' build -q
}

build() {
  systemctl stop cupola-testlab 2>/dev/null || true
  pull_images
  build_images
  as_lab bash test/e2e/testlab/bootstrap.sh "$@"
  testlab proxies
  testlab doctor
  testlab snapshot golden --force
}

case "${1:-}" in
  install) install_lab ;;
  build) shift; load_settings; build "$@" ;;
  serve)
    # In the service's own process, so that stopping the service stops it.
    load_settings
    lab_user
    cd "$REPO"
    exec "${LAB_USER[@]}" python3 test/e2e/testlab/testlab.py serve --shared
    ;;
  run) shift; load_settings; testlab "$@" ;;
  *) sed -n '3,11p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2 ;;
esac
