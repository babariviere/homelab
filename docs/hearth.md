# Hearth host

`hearth` is the role for Bastien's always-on assistant host. The OS image is
`ghcr.io/babariviere/hearth-os`, built from the shared `fleet` stage and
signed/promoted by the same CI pipeline as `home-os` and `forge-os`.

The image is deliberately a clean fleet base plus the libraries Hermes needs:

- signed bootc trust and unattended updates;
- Tailscale, tuned, Podman, restic and the common fleet helpers;
- Chromium/Playwright runtime libraries and `libatomic`;
- Clang/`lld` and system Node.js/npm for Blood builds and Languid's CLI;`;
- the Fedora Agent Screen stack (`tigervnc-x11-server`, Xfce, X utilities,
  fonts) so `computer_use` and headed Chromium can have a virtual display;
- no public ingress and no application Quadlets.

The assistant itself is installed under its user's home directory (for example
`/home/hearth/.hermes`) rather than baked into `/usr`. Its code, skills,
sessions, memory and provider credentials therefore update independently of
the OS image and survive a bootc upgrade. Host-specific state and credentials
never belong in this repository.

## Build and publish

`just build-hearth` builds `localhost/hearth-os:candidate` locally. Main CI
builds and promotes `hearth-os:latest` through the same signing gate as the
other fleet images; `scripts/promote-fleet-image` accepts only the allowlisted
image repositories.

## First boot

Install the signed image, set the host's role environment to `FLEET_ROLE=hearth`,
then follow the trust/bootstrap steps in [forge.md](forge.md). The image
already ships the trust policy and `fleet-require-trust` guard; keep the
unattended update timer stopped until the booted digest and policy are checked.
The assistant migration will populate the user home and its service separately.

## USB install

Build the unattended installer ISO on a Linux host with Podman and `just`
(Bazzite is fine; run from the repository root):

```bash
git clone https://github.com/babariviere/homelab.git
cd homelab
just build-hearth-iso
```

The ISO is written to `output/bootiso/install.iso`. Confirm the USB device
name before writing — the whole device will be erased:

```bash
lsblk -o NAME,SIZE,MODEL,TRAN
sudo dd if=output/bootiso/install.iso of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Replace `/dev/sdX` with the USB key (for example `/dev/sda`, **not** a
partition like `/dev/sda1`). Fedora Media Writer can also write the ISO.

The kickstart installs without prompts: it wipes the internal disk, uses
Btrfs, sets hostname `hearth`, creates `admin` with the single pinned SSH key
from `disk_config/iso-hearth.toml`, locks the local password, grants `admin`
passwordless sudo, switches to the signed `hearth-os:latest` origin over the
network, then ejects the USB and reboots.
Connect Ethernet before plugging the USB in; no monitor or keyboard is needed
after selecting the USB once in the UEFI boot menu (often F7, F11 or Esc;
disable Secure Boot if it does not boot).

After the reboot, connect with your SSH key (`ssh admin@hearth`, or the DHCP
address if LAN DNS has not caught up), then verify:

```bash
sudo bootc status
sudo /usr/libexec/fleet-require-trust
```

`bootc status` should name `ghcr.io/babariviere/hearth-os:latest` with
`containerPolicy`. Keep the update timer stopped if the guard fails. Log in
over SSH and run `sudo tailscale up --ssh` to join the tailnet.
