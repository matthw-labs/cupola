#!/bin/sh
# Whether Proxmox is up as its owner means it: its page answers, and the guests
# that start with it have started. Once that was true, only the page counts:
# whoever stops a guest afterwards has not broken the house.
curl -fsSk -o /dev/null https://127.0.0.1:8006/ && [ -e /etc/pve/local/pve-ssl.pem ] || exit 1
[ ! -e /run/guests-started ] || exit 0
for guest in $(grep -l '^onboot: 1' /etc/pve/qemu-server/*.conf /etc/pve/lxc/*.conf 2>/dev/null); do
  id=$(basename "$guest" .conf)
  case "$guest" in
    */lxc/*) lxc-info -n "$id" -s | grep -q RUNNING || exit 1 ;;
    *) qm agent "$id" ping >/dev/null 2>&1 || exit 1 ;;
  esac
done
touch /run/guests-started
