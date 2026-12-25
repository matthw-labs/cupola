#!/bin/sh
# The whole life of the house's virtual machines: a name, an address, the guest
# agent, and a prompt on the screen and on the serial port.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
mount -t proc proc /proc
mount -t sysfs sys /sys
mount -t devtmpfs dev /dev
mkdir -p /dev/pts /run /dev/virtio-ports
mount -t devpts pts /dev/pts
for module in virtio_pci virtio_console virtio_net virtio_balloon virtio_scsi virtio_blk; do
  modprobe "$module" 2>/dev/null
done
hostname homelab-guest
# Nobody here makes the name the agent looks for.
for port in /sys/class/virtio-ports/*; do
  [ -f "$port/name" ] || continue
  ln -sf "../$(basename "$port")" "/dev/virtio-ports/$(cat "$port/name")"
done
ip link set lo up
if ip link set eth0 up 2>/dev/null; then
  ip addr add "10.88.0.$((100 + 0x$(cut -d: -f6 /sys/class/net/eth0/address) % 100))/24" dev eth0
fi
printf 'root:x:0:0:root:/root:/bin/sh\n' >/etc/passwd
printf 'NAME="Homelab guest"\nID=homelab\nVERSION_ID=1\nPRETTY_NAME="Homelab guest 1"\n' >/etc/os-release
(while true; do qemu-ga -m virtio-serial -p /dev/virtio-ports/org.qemu.guest_agent.0; sleep 5; done) >/dev/null 2>&1 &
# How the agent, and BusyBox's own `poweroff`, turn it off.
printf '#!/bin/sh\npoweroff -f\n' >/sbin/shutdown
chmod 755 /sbin/shutdown
trap 'poweroff -f' USR2 TERM
prompt() { while true; do setsid sh -c "exec sh -l <>/dev/$1 >&0 2>&1"; sleep 1; done; }
echo 'Homelab guest is up' >/dev/tty1
prompt ttyS0 &
prompt tty1 &
# In a loop: a signal ends the wait, after its trap has run.
while true; do wait; done
