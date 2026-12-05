# Homelab

Two servers share a [bootc](https://github.com/bootc-dev/bootc) build based on
[ucore](https://github.com/ublue-os/ucore). They boot separate images:

| Image role | Purpose |
|---|---|
| Home | Home automation, documents, books and scrobbling |
| Forge | Tangled Git hosting and CI |

Role names in paths, images, and systemd units are logical labels, not
SSH targets. Keep the actual SSH targets in your local SSH config. Keep
service domains, ingress routes, addresses, identities, and credentials
in operator-managed files outside the checkout. Before upgrading an
existing installation, preserve its working configuration and provision
the host-local settings described in each runbook.

## Forge: access and security

Use [tangled.org](https://tangled.org/) to manage repositories and pipelines.
Knot stores the repos; spindle runs their CI. Check the configured Knot
URL at `/xrpc/_health` and spindle at `/_health`.

- Forward TCP **443** (Caddy HTTPS) and **2222** (Git SSH) to the Git host.
  Do not forward admin SSH, backup traffic, or backend ports 5555 and 6555.
- Public DNS must resolve both names to the WAN endpoint. If clients
  use split DNS, verify their answers point to the Git host.

- Knot requires push permission and a registered SSH key. Spindle has closed
  admission and allows two concurrent jobs in a separate NixOS VM. The VM's
  firewall blocks new connections to forge, private networks, and the tailnet.
  Keep backup, signing, and deployment credentials out of CI workflows.
- The weekly `forge-update-review.timer` **reports**, but does not deploy,
  changes to the Forge OS image, Knot 2's amd64 digest, and the spindle
  source release. Read `journalctl -u forge-update-review.service` on forge.
  A matching digest is not a vulnerability scan.

See the [forge runbook](docs/forge.md) for deployment and repository migration.

Both hosts track their role's `:latest` OS image. CI promotes the signed
digest to that tag. The bootc update timer fetches new images and reboots
the host to apply them. This does not change application image pins.

## Backups

Each host sends a nightly encrypted restic snapshot to an append-only
repository on the other host. Forge includes knot state and the spindle VM's
persistent disk. The spindle recovery drill checked SQLite integrity and
matched the restored signing key to the live public DID, without stopping CI.
Keep an off-site copy and escrow the recovery passwords separately.
See [peer backups and restore procedures](docs/backups.md).
For a third copy at another site, see [off-site backups](docs/offsite.md).

## Home services

Systemd manages these containers through [Podman Quadlets](https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html).

| Service | Purpose |
|---|---|
| [Caddy](https://caddyserver.com/) | Reverse proxy with automatic HTTPS via Cloudflare DNS |
| [cloudflared](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/) | Public tunnel for selected Home services |
| [Tranquil PDS](docs/tranquil-pds.md) | Optional invite-only AT Protocol account host, backed up to Forge |
| [Multi-Scrobbler](docs/multi-scrobbler.md) | Send new Spotify plays to Teal.fm and Rocksky |
| [Piper](docs/piper.md) | Manual rollback for Spotify to Teal.fm |
| [Paperless-ngx](https://docs.paperless-ngx.com/) | Document management |
| [SilverBullet](https://silverbullet.md/) | Markdown note-taking / wiki |
| [libook](https://github.com/babariviere/libook) | Shared library for friends (Kobo sync, KOReader, Hardcover), behind the tunnel |
| [Suwayomi](https://github.com/Suwayomi/Suwayomi-Server) | Manga source for libook's embedded curator (Tachiyomi extensions, including the French scantrad ones) |
| [Home Assistant](https://www.home-assistant.io/) | Home automation hub (also the Apple HomeKit bridge) |
| [Matter Server](https://github.com/matter-js/matterjs-server) | Matter controller for Home Assistant |

### Home updates

- The OS image is built via GitHub Actions and pushed to `ghcr.io/babariviere/home-os`
- The server runs `bootc-fetch-apply-updates` to automatically pull and apply OS updates
- Container images are kept up to date via `podman-auto-update`
- Each service group has its own isolated Podman network, bridged to Caddy for reverse proxy access
- TLS certificates are provisioned automatically by Caddy using Cloudflare DNS-01 challenges

Read Home Assistant logs with `podman logs --tail 100 homeassistant`.
Podman limits the container log to 100 MB. Home Assistant does not
write a second copy to `/config/home-assistant.log`.

## Home networking

The host lives on the **Servers** VLAN (10). Most services need nothing more than that.

Matter-over-Thread is the exception. The HomePods that act as Thread border routers
are on the **Default** VLAN (1), and Matter-over-Thread requires the Home Assistant
host to share an L2 segment with a Thread border router (link-local Router
Advertisements and Neighbor Discovery do not cross VLANs, so cross-VLAN routing
cannot reach the Thread mesh).

The NetworkManager VLAN profile needs a site-specific Thread route with
the correct mesh prefix and border router next hop. Keep the live route
on the home host. Update it if the HomePod or mesh prefix changes.
Configure Home Assistant's trusted proxies in its host-local state.

### Firewall

firewalld is active and its zone definitions are baked into the image
(`hosts/home/build/firewalld/zones/*.xml`, installed by `hosts/home/build/build.sh`), so the
host firewall is reproducible on reprovision. Interface-to-zone mapping is done by
NetworkManager:

- `enp1s0` (Servers VLAN) -> zone `public`
- `enp1s0.1` (Default VLAN) -> zone `FedoraServer` (set in the keyfile)

Home Assistant's HomeKit Bridge advertises on `enp1s0` and needs
mDNS plus its HAP ports open. Both zones open `mdns` and `21063-21080/tcp` (the
HomeKit Bridge is on `21064`, camera accessories on `21066`-`21068`; the range
leaves headroom for more bridge instances). The `public` zone also carries the
published service ports (Caddy-fronted `8000`/`3000`).

Note there is no host firewall restricting the Default-VLAN leg (`enp1s0.1`) itself,
so the host is reachable from the Default VLAN. Locking that down is a future
improvement.

### Home remote access

Private services are reachable on the LAN and over Tailscale. The router
forwards no inbound ports to the home host. Caddy uses Cloudflare DNS-01.
Map libook, Piper, and (when provisioned) the PDS by exact hostname in
the private tunnel configuration. Leave the final 404 rule in place.
Store tunnel credentials in the `cloudflared-creds` Podman secret.

## Building

Requires [just](https://just.systems/) and Podman.

```bash
just build
just build-forge
```

To build a QCOW2 VM image or ISO for installation:

```bash
just build-qcow2
just build-iso
```
