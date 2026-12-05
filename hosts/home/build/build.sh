#!/bin/bash

set -ouex pipefail

### Install packages

# Packages can be installed from any enabled yum repo on the image.
# RPMfusion repos are available by default in ublue main images
# List of rpmfusion packages can be found here:
# https://mirrors.rpmfusion.org/mirrorlist?path=free/fedora/updates/39/x86_64/repoview/index.html&protocol=https&redirect=1

# this installs a package from fedora repos
# dnf5 install -y tmux

# Use a COPR Example:
#
# dnf5 -y copr enable ublue-os/staging
# dnf5 -y install package
# Disable COPRs so they don't end up enabled on the final image:
# dnf5 -y copr disable ublue-os/staging

echo "containers:2147483647:2147483648" > /etc/subuid
echo "containers:2147483647:2147483648" > /etc/subgid
echo "root:1000000:1000000000" >> /etc/subuid
echo "root:1000000:1000000000" >> /etc/subgid
# The ranges above belong to the user "containers"; create it at boot.
install -Dm0644 /ctx/sysusers/containers.conf /usr/lib/sysusers.d/containers.conf

systemctl enable podman.socket
systemctl enable podman-auto-update.timer
systemctl enable cockpit.service

# Performance Co-Pilot: pcp-zeroconf ships in the base image and auto-enables
# pmcd/pmlogger/pmie, but we run no consumer (no Cockpit/Grafana here) and the
# daemons were hitting SELinux denials on the read-only bootc host. Mask them so
# they never start; this removes the need for the local SELinux workaround.
systemctl mask pmcd.service pmlogger.service pmie.service

# Ensure we reboot on update
sed -i 's|^ExecStart=.*|ExecStart=/usr/bin/bootc update --apply --quiet|' /usr/lib/systemd/system/bootc-fetch-apply-updates.service

# Tagged VLAN leg for Matter-over-Thread.
# The image supplies the VLAN, not the site-specific Thread mesh route.
# Before upgrading or provisioning, manage a complete root-owned 0600 profile
# under /etc/NetworkManager/system-connections/thread-vlan1.nmconnection.
# Keep the UUID and set [ipv6] route1=<mesh-prefix>/<length>,<border-router>.
# On bootc upgrades, mark the old image profile as locally changed (e.g.
# add a comment) so the /etc merge preserves it rather than removing it.
# The local profile overrides the image default. Without it, the VLAN still
# comes up but the static route to the Thread devices is absent.
install -Dm0600 /ctx/system-connections/thread-vlan1.nmconnection \
  /usr/lib/NetworkManager/system-connections/thread-vlan1.nmconnection

# Firewall: ship the firewalld zone definitions so the host firewall is
# reproducible on reprovision. public = enp1s0 (Servers VLAN),
# FedoraServer = default/enp1s0.1 (Default VLAN). Both open mDNS + the HomeKit
# HAP port range (21063-21080) for the Home Assistant HomeKit Bridge; public
# also carries the published service ports. Interfaces are mapped to zones by
# NetworkManager. See README for details.
install -Dm0644 /ctx/firewalld/zones/public.xml /etc/firewalld/zones/public.xml
install -Dm0644 /ctx/firewalld/zones/FedoraServer.xml /etc/firewalld/zones/FedoraServer.xml

# Ship a verified seed. Home Assistant needs no download on first boot.
hacs=/usr/share/fleet/hacs
install -Dm0755 /ctx/install-hacs "$hacs/install-hacs"
curl -fsSL https://github.com/hacs/integration/releases/download/2.0.5/hacs.zip -o "$hacs/hacs.zip"
echo "97be6b824a4f38e683728cc6dd72367f6b8bad0a43428b1b3b987a3087adf413  $hacs/hacs.zip" | sha256sum -c -
