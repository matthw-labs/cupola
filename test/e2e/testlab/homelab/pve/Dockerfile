# Proxmox VE 9.3, the real one, out of its own repository. It is a container and
# not the installer's machine, so it has no kernel of its own: the lab's machine
# lends it. Everything the app talks to is there: the API, the cluster's file
# system, the storages, the tasks, QEMU and LXC.
# The disk of the house's virtual machines: a kernel and a system small enough to
# live in memory, with the QEMU guest agent the app asks things of.
FROM alpine:3.23@sha256:469c9ea410b9215eaee7976ba6c0639039b444be8e5d638f7abbada189971eb2 AS guest
RUN apk add --no-cache syslinux mtools dosfstools qemu-img
RUN set -eux; \
    mkdir -p /root-fs/etc/apk; cp -r /etc/apk/keys /etc/apk/repositories /root-fs/etc/apk/; \
    apk add --no-cache --root /root-fs --initdb \
      alpine-baselayout busybox busybox-binsh musl-utils kmod qemu-guest-agent linux-virt; \
    # Of the kernel's modules, the ones a QEMU machine needs.
    cd /root-fs/lib/modules/*; \
    find kernel -type f ! -path '*virtio*' ! -name 'failover.ko*' ! -name 'net_failover.ko*' -delete; \
    depmod -b /root-fs "$(basename "$PWD")"; \
    mv /root-fs/boot/vmlinuz-virt /vmlinuz; rm -rf /root-fs/boot /root-fs/var/cache/apk
COPY guest-init.sh /root-fs/init
RUN set -eux; \
    chmod 755 /root-fs/init; \
    (cd /root-fs && find . | cpio -o -H newc 2>/dev/null | gzip -9) >/initrd; \
    printf 'DEFAULT lab\nLABEL lab\n KERNEL vmlinuz\n INITRD initrd\n APPEND console=tty0 console=ttyS0 quiet\n' >/syslinux.cfg; \
    truncate -s 64M /disk.raw; mkfs.vfat -n HOMELAB /disk.raw; \
    mcopy -i /disk.raw /vmlinuz /initrd /syslinux.cfg ::; \
    syslinux --install /disk.raw; \
    qemu-img convert -c -O qcow2 /disk.raw /homelab-guest.qcow2; ls -la /homelab-guest.qcow2

FROM debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979

ENV DEBIAN_FRONTEND=noninteractive container=docker
ADD https://enterprise.proxmox.com/debian/proxmox-archive-keyring-trixie.gpg /usr/share/keyrings/proxmox-archive-keyring.gpg
RUN set -eux; \
    chmod 644 /usr/share/keyrings/proxmox-archive-keyring.gpg; \
    printf '%s\n' 'Types: deb' 'URIs: http://download.proxmox.com/debian/pve' \
      'Suites: trixie' 'Components: pve-no-subscription' \
      'Signed-By: /usr/share/keyrings/proxmox-archive-keyring.gpg' \
      >/etc/apt/sources.list.d/proxmox.sources; \
    # Debian's image leaves every package's documentation out, and Proxmox keeps
    # its first list of templates there.
    echo 'path-include=/usr/share/doc/pve-manager/*' >>/etc/dpkg/dpkg.cfg.d/docker; \
    # What Proxmox's own installer leaves behind while it works: the packages
    # then do not look for a cluster that is not up yet.
    touch /proxmox_install_mode; \
    printf '#!/bin/sh\nexit 101\n' >/usr/sbin/policy-rc.d; \
    chmod 755 /usr/sbin/policy-rc.d; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      systemd systemd-sysv dbus ca-certificates curl iproute2 procps zstd \
      cpio e2fsprogs iptables kmod openssh-client \
      qemu-server pve-container pve-firewall pve-ha-manager; \
    apt-get install -y --no-install-recommends pve-manager=9.3.1; \
    # Without a subscription this one answers 401, and people switch it off.
    echo 'Enabled: false' >>/etc/apt/sources.list.d/pve-enterprise.sources; \
    rm -rf /proxmox_install_mode /usr/sbin/policy-rc.d /var/lib/apt/lists/* \
      /var/cache/apt/archives/*.deb; \
    # Proxmox makes the disk of a template immutable, and then the lab could not
    # put its own state back. It carries on without.
    ln -sf /bin/true /usr/bin/chattr; \
    # What asks for hardware, or for a machine that is not a container.
    systemctl mask systemd-udevd.service systemd-udev-trigger.service \
      systemd-modules-load.service watchdog-mux.service postfix.service \
      pve-daily-update.timer networking.service systemd-networkd.service \
      systemd-resolved.service ssh.service rpcbind.service rpcbind.socket

COPY --from=guest /homelab-guest.qcow2 /usr/share/homelab/
COPY interfaces /etc/network/interfaces
COPY homelab.service /etc/systemd/system/
COPY --chmod=755 ready.sh /usr/local/bin/homelab-ready
# LXC's containers read their own memory and processors through it, and it will
# not start where it finds itself in a container.
COPY lxcfs.conf /etc/systemd/system/lxcfs.service.d/homelab.conf
RUN echo 'root:cupola-lab-pass' | chpasswd && systemctl enable homelab.service

STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
