#!/bin/sh
# The Docker host of the homelab house: a daemon of its own, the managers on it,
# and the household's containers as they should be. `/run/settled` says that all
# of it is so, which is what the service's health check looks for.
set -eu
rm -f /run/settled

dockerd-entrypoint.sh dockerd \
  --host=unix:///var/run/docker.sock \
  --insecure-registry=registry.home.test:5000 \
  --default-address-pool=base=10.90.0.0/16,size=24 &
daemon=$!
# Asked to stop, it stops the containers in order and then goes.
trap 'kill -TERM "$daemon"; wait "$daemon"; exit 0' TERM INT

until docker info >/dev/null 2>&1; do
  kill -0 "$daemon"
  sleep 1
done
# A host that could not be put right stops here, and says it: left up, whoever
# waits for it would wait for the whole of its patience.
if ! sh /homelab/docker/settle.sh; then
  echo 'homelab: the Docker host could not be put right' >&2
  kill -TERM "$daemon"
  wait "$daemon"
  exit 1
fi
touch /run/settled
wait "$daemon"
