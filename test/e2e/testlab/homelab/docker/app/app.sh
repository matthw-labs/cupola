#!/bin/sh
# What every container of the household runs: it says a line now and then, as a
# service does, and leaves at once when it is asked to.
#
#   MODE=serve   stays up (the default)
#   MODE=crash   says why and exits 1
#   MODE=done    does its job and exits 0
#   EVERY=5      seconds between two lines
name=${NAME:-app}
trap 'echo "$name: stopping"; exit 0' TERM INT

echo "$name $VERSION.0.0 starting"
case "${MODE:-serve}" in
  crash)
    echo "$name: FATAL: password authentication failed for user \"$name\"" >&2
    exit 1
    ;;
  done)
    echo "$name: 3 files copied"
    exit 0
    ;;
esac
count=0
while true; do
  count=$((count + 1))
  case $((count % 7)) in
    0) echo "$name: WARN slow answer from upstream (1.8s)" >&2 ;;
    3) printf '%s: \033[32m200\033[0m GET /api/items?page=%s\n' "$name" "$count" ;;
    *) echo "$name: request $count served" ;;
  esac
  sleep "${EVERY:-5}" &
  wait $!
done
