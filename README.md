# Homelab

Two servers share a [bootc](https://github.com/bootc-dev/bootc) build based on
[ucore](https://github.com/ublue-os/ucore). They boot separate images:

| Host | LAN address | Image | Role |
|---|---|---|---|
| `ducky` | `192.168.1.173` | `ghcr.io/babariviere/home-os` | Home automation, documents and books |
| `forge` | `192.168.1.172` | `ghcr.io/babariviere/forge-os` | Tangled Git hosting and CI |

## Forge: access and security

Use [tangled.org](https://tangled.org/) to manage repositories and pipelines.
[Knot](https://knot.babariviere.com/xrpc/_health) stores the repos;
[spindle](https://spindle.babariviere.com/_health) runs their CI. Those links
are health checks, not dashboards. The account uses its existing PDS.

- UniFi forwards TCP **443** (Caddy HTTPS) and **2222** (Git SSH) to forge.
  Do not forward admin SSH, backup traffic, or backend ports 5555 and 6555.
- Public DNS must resolve both names to the WAN IP. If a tailnet client gets
  an empty page, check `tailscale dns query spindle.babariviere.com`. Exact
  NextDNS rewrites for `knot.babariviere.com` and `spindle.babariviere.com`
  should point to forge (`100.68.154.86`), not ducky.
- Knot requires push permission and a registered SSH key. Spindle has closed
  admission and allows two concurrent jobs in a separate NixOS VM. The VM's
  firewall blocks new connections to forge, private networks, and the tailnet.
  Keep backup, signing, and deployment credentials out of CI workflows.
- The weekly `forge-update-review.timer` **reports**, but does not deploy,
  changes to the forge candidate image, Knot 2's amd64 digest, and the spindle
  source release. Read `journalctl -u forge-update-review.service` on forge.
  A matching digest is not a vulnerability scan.

See the [forge runbook](docs/forge.md) for deployment and repository migration.

## Backups

Each host sends a nightly encrypted restic snapshot to an append-only
repository on the other host. Forge includes knot state and the spindle VM's
persistent disk. The spindle recovery drill checked SQLite integrity and
matched the restored signing key to the live public DID, without stopping CI.
Keep an off-site copy and escrow the recovery passwords separately.
See [peer backups and restore procedures](docs/backups.md).

## Home services

Systemd manages these containers through [Podman Quadlets](https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html).

| Service | Purpose |
|---|---|
| [Caddy](https://caddyserver.com/) | Reverse proxy with automatic HTTPS via Cloudflare DNS |
| [cloudflared](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/) | Cloudflare Tunnel exposing libook and Piper publicly |
| [Piper](docs/piper.md) | Scrobble Spotify plays to teal.fm |
| [Paperless-ngx](https://docs.paperless-ngx.com/) | Document management |
| [SilverBullet](https://silverbullet.md/) | Markdown note-taking / wiki |
| [libook](https://github.com/babariviere/libook) | Shared library for friends at `libook.club` (Kobo sync, KOReader, Hardcover), behind the tunnel |
| [Suwayomi](https://github.com/Suwayomi/Suwayomi-Server) | Manga source for libook's embedded curator (Tachiyomi extensions, including the French scantrad ones) |
| [Home Assistant](https://www.home-assistant.io/) | Home automation hub (also the Apple HomeKit bridge) |
| [Matter Server](https://github.com/matter-js/matterjs-server) | Matter controller for Home Assistant |

### Home updates

- The OS image is built via GitHub Actions and pushed to `ghcr.io/babariviere/home-os`
- The server runs `bootc-fetch-apply-updates` to automatically pull and apply OS updates
- Container images are kept up to date via `podman-auto-update`
- Each service group has its own isolated Podman network, bridged to Caddy for reverse proxy access
- TLS certificates are provisioned automatically by Caddy using Cloudflare DNS-01 challenges

## Home networking

The host lives on the **Servers** VLAN (10). Most services need nothing more than that.

Matter-over-Thread is the exception. The HomePods that act as Thread border routers
are on the **Default** VLAN (1), and Matter-over-Thread requires the Home Assistant
host to share an L2 segment with a Thread border router (link-local Router
Advertisements and Neighbor Discovery do not cross VLANs, so cross-VLAN routing
cannot reach the Thread mesh).

To bridge this without moving the host onto the Default VLAN, a tagged VLAN-1
sub-interface (`enp1s0.1`) is baked into the image as a NetworkManager keyfile
(`build_files/system-connections/thread-vlan1.nmconnection`, installed by
`build_files/build.sh`). It:

- gives the host an IPv4 + IPv6 presence on the Default VLAN (with `never-default`
  so the default route stays on the Servers VLAN), enough for Matter/AirPlay mDNS
  and for reaching the Thread border routers;
- adds a static route into the Thread mesh: `fda8:17d7:bdc4::/64` via a HomePod's
  link-local (`fe80::cd:4530:355d:40c`).

Caveats:

- The static route is pinned to one HomePod's link-local and the current Thread
  prefix. If that HomePod is removed or the Thread network is re-formed (prefix
  changes), the route in the keyfile must be updated.
- Home Assistant's `configuration.yaml` also needs `http.trusted_proxies` for the
  Caddy `home.babariviere.com` vhost; that lives in the container's state dir
  (`/var/lib/homeassistant`), not in this image.

### Firewall

firewalld is active and its zone definitions are baked into the image
(`build_files/firewalld/zones/*.xml`, installed by `build_files/build.sh`), so the
host firewall is reproducible on reprovision. Interface-to-zone mapping is done by
NetworkManager:

- `enp1s0` (Servers VLAN) -> zone `public`
- `enp1s0.1` (Default VLAN) -> zone `FedoraServer` (set in the keyfile)

Home Assistant's HomeKit Bridge advertises on `enp1s0` (`192.168.1.173`) and needs
mDNS plus its HAP ports open. Both zones open `mdns` and `21063-21080/tcp` (the
HomeKit Bridge is on `21064`, camera accessories on `21066`-`21068`; the range
leaves headroom for more bridge instances). The `public` zone also carries the
published service ports (Caddy-fronted `8000`/`3000`).

Note there is no host firewall restricting the Default-VLAN leg (`enp1s0.1`) itself,
so the host is reachable from the Default VLAN. Locking that down is a future
improvement.

### Home remote access

Everything is private by default: services are reachable on the LAN and over
Tailscale only, and the router forwards no inbound ports to ducky (Caddy still gets valid
certificates via Cloudflare DNS-01, which needs no inbound connectivity).

The public home services are **libook** and **Piper**. The outbound Cloudflare Tunnel forwards
`libook.club` to `http://libook:8080` and `piper.babariviere.com` to `http://piper:8080` over the caddy network. Other hostnames
return 404. The router needs no inbound ports.

Tunnel bootstrap is a one-time step this repo cannot bake in (the credentials are
a runtime secret): create the tunnel, run `cloudflared tunnel route dns` to add
the public CNAME, and store the credentials JSON as the podman secret
`cloudflared-creds`. The tunnel UUID lives in `quadlets/cloudflared/config.yml`.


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
