# Peer backups

Each host writes encrypted restic snapshots to a separate, append-only
repository on the other host. Do not initialize home’s repository on the host being replaced.
Wait until forge has booted and its old data has been removed.

## Receiver (repeat on each host)

Use the peer’s role as the username: `home` on forge, `forge` on home.
As root, create `/etc/fleet-backup` and `/var/lib/fleet-incoming` with
mode 0700. Use a dedicated filesystem or disk quota for incoming data.
Measure home first: libook alone occupied 93 GiB at preflight. Leave room
for updates, CI scratch space, and database growth. A per-repo limit alone
is not a filesystem quota.

Set `/etc/fleet-backup/receiver.env` (0600) to this line, replacing the IP
with the receiver's private LAN IP and the limit with a byte count:

```ini
OPTIONS=--listen <lan-ip>:8585 --append-only --private-repos --max-size <bytes> --tls --tls-cert /tls/cert.pem --tls-key /tls/key.pem --tls-min-ver 1.3
```

Create a bcrypt password entry **before starting the receiver**:
`htpasswd -Bc /etc/fleet-backup/htpasswd <peer-role>` for a new file.
Use a unique transport password per peer and mode 0600. The receiver
mounts this file read-only. Recreate/restart its container after replacing
the file. Provision the server certificate and private key in
`/etc/fleet-backup/tls` (0700); its SAN must include the receiver IP.
Copy **only the public certificate** to the peer over trusted SSH.
Restrict TCP 8585 to the peer's LAN IP in the receiver firewall.
Do not use a public proxy or open a WAN port.
Run `systemctl daemon-reload && systemctl start fleet-receiver`; verify the
listener is bound only to the LAN IP with `ss -lnt`. Do not port-forward it.

## Sender (repeat on each host)

Set `/etc/fleet-backup/client.env` (0600) with these keys:

```ini
FLEET_ROLE=<this-role>
RESTIC_REPOSITORY=rest:https://<receiver-lan-ip>:8585/<this-role>/
RESTIC_CACERT=/etc/fleet-backup/peer.crt
RESTIC_REST_USERNAME=<this-role>
RESTIC_REST_PASSWORD=<transport-password>
RESTIC_PASSWORD_FILE=/etc/fleet-backup/repository.key
```

Generate a **different** random repository encryption password per sender.
Store it in the named file, mode 0600, and escrow a copy outside both machines.
Use shell-safe values, no tracing. In a root shell, load the environment
(`set -a; source /etc/fleet-backup/client.env; set +a`). For a **new**
repository run `restic init`. For an existing one run `restic snapshots`.
Start `fleet-backup.service` manually and check the journal and snapshot.
Only after a successful restore, enable `fleet-backup.timer` with `--now`.

The sender snapshots this fleet's Btrfs root subvolume, then reads an explicit
list of application paths, never the incoming repository. Home captures
the listed application trees from the point-in-time snapshot.
Forge captures Knot data, its config, and the spindle VM directory. New
snapshots do not contain the Knot master key. Before starting a restored
Knot, [import the original key from escrow](forge.md#knot). Older snapshots
can contain the original assignment under `lib/fleet-backup-work/exports/knot.env`.
The Btrfs snapshot captures the running VM disk as if power had been cut.
Restore the disk into an isolated directory; rebuild the VM from the matching
pinned flake. Never run two copies with the same signing key on the network.
For an offline check, run `qemu-img check` on the restored qcow2. Convert a
scratch copy to raw, replay its ext4 journal, and extract the spindle database
(including WAL if present) and signing key. Run SQLite `PRAGMA integrity_check`
and compare the recovered key's public point with the live DID document. Keep
the scratch directory root-only and delete it afterwards. This is not a full-host
backup. Keep an independent inventory and offline copies of Podman secrets,
signing keys, and recovery credentials.

## Piper and site configuration

Home includes the rootful `piper-data` volume and stages five required files from
`/etc`: `piper/site.env`, `piper/credentials.env`, `caddy/Caddyfile`,
`cloudflared/config.yml`, and `libook/config.toml`. Forge stages
`/etc/forge/Caddyfile` and `/etc/knot/config.toml`. A missing
or symlinked site file fails the run. Do not edit these files during backup.

After deployment, restore one new snapshot per role into an empty, private
directory. The staged files are under `lib/fleet-backup-work/site/etc/`.
Compare them with the originals without printing their contents. On a
replacement host, install them under the matching `/etc` paths with the
ownership, read permissions, and SELinux labels their services require.
Keep both Piper env files root-owned and mode 0600. Store Piper's Spotify
client secret and AT Protocol signing key in separate escrow.

On a host switched to Piper before the image update, check
`systemctl show fleet-backup.service -p BindReadOnlyPaths`. If the
temporary `90-piper.conf` still mounts a local backup script, first
confirm the booted `/usr/libexec/fleet/backup` includes the Piper volume
and both env files. Then remove that service drop-in and run
`systemctl daemon-reload` so future image updates supply the script.

For a Piper drill, restore `lib/containers/storage/volumes/piper-data/_data`
from one snapshot. This backup expects the default rootful volume location
on the snapshotted subvolume. It copies the whole database directory,
including SQLite journal files, not the Podman store. On an isolated host
with Piper stopped, copy its contents into the empty volume, preserving
ownership and modes. Run SQLite's `PRAGMA integrity_check` on the restored
`piper.db`. Recreate the two Podman secrets before starting Piper. Block
outbound traffic during the drill to prevent duplicate plays.
Caddy's runtime state and the Paperless Redis volume are not included.

## Optional Tranquil PDS (Home only)

Home skips Tranquil only when both the site file and the state directory
are absent. If the site file disappears after setup, backup fails rather
than silently dropping the PDS. The sender stages **only** the host-local
`/etc/tranquil-pds/site.env` (0600)
before taking the snapshot. Do not edit the configuration or change mounts
during backup. Keep credentials, including any SMTP password, in rootful
Podman secrets. Escrow secret names and values outside both hosts. Restic
does not copy the Podman secret store.

The two bind sources, `/var/lib/tranquil-pds/postgres` and
`/var/lib/tranquil-pds/blobs`, must be ordinary directories on the same
snapshotted Btrfs subvolume. Separate mounts, nested subvolumes, external
tablespaces and relocated WAL are not supported. The backup includes the
whole PostgreSQL 18 parent directory (container path `/var/lib/postgresql`,
cluster `18/docker`), including WAL, and the blob tree at the same instant.
This is a crash-consistent physical backup, not a SQL dump. An enabled PDS
with missing state fails the backup; check the journal rather than assuming
all Home applications were saved.

**Isolated restore drill:**

1. Select one completed `--host home --tag fleet` snapshot by ID. Inspect
   `restic ls <id>` for both state trees and
   `lib/fleet-backup-work/tranquil/site.env`. Restore that ID into an empty
   root-only directory. Never combine database and blobs from different IDs.
2. On an isolated scratch host, keep both services stopped and block ingress
   and egress (including SMTP and federation). Copy the two restored trees
   from `lib/tranquil-pds/` to their corresponding bind sources. Preserve
   numeric ownership and modes, and apply the expected SELinux volume labels.
   Recreate rootful Podman secrets from escrow, not from restic. Install the
   restored site.env at its original path, root-owned and mode 0600.
3. Start only the matching pinned PostgreSQL 18 image on the scratch data.
   Mount the **parent** at `/var/lib/postgresql`. Verify PostgreSQL replays
   WAL and accepts a query against the existing PDS database. Do not run
   initdb, reset WAL, or start a different major version to force recovery.
4. Start the matching PDS privately. Read a known repository record, fetch
   a referenced blob and compare its content hash with the expected value.
   Record the snapshot ID and result, then remove the scratch data and
   secrets. Never publish a second instance with the same identity.

## Check the sender sandbox before rollout

Use a disposable bootc VM with the fleet disk layout. Keep the timer off.
Outside the service, run `findmnt -n -o FSROOT /sysroot` and
`findmnt -n -o FSROOT /var`. Expect `/root` and
`/root/ostree/deploy/default/var`, respectively. In that VM only, add a
runtime drop-in for `fleet-backup.service`:

```ini
[Service]
EnvironmentFile=
ExecStart=
ExecStart=/usr/bin/findmnt -n -o FSROOT /sysroot
ExecStart=/usr/bin/findmnt -n -o FSROOT /var
ExecStart=/usr/bin/btrfs subvolume snapshot -r /sysroot /var/lib/fleet-backup-work/sandbox-probe
ExecStart=/usr/bin/btrfs subvolume delete /var/lib/fleet-backup-work/sandbox-probe
```

Confirm `sandbox-probe` does not already exist. Start the unit once. Check
that the journal shows the same two roots and the unit succeeds. Verify the
probe is gone. This tests creation and cleanup through the writable state
directory with `ProtectSystem=strict` and `PrivateDevices=yes` in effect.
It does not contact a receiver or need credentials. Discard the VM.

## Recovery drill (one snapshot per role)

On an isolated recovery host, load the sender environment in a private root
shell with tracing off. Use the escrowed repository password, not a copy
from the machine being recovered. Use encrypted scratch storage with room
for the selected restore. Allow access to the repository, but do not expose
restored services or give them outbound network access.

For a small first check, restore one staged file. Replace the scratch parent
with the mount point of the encrypted scratch disk. Stop on any error:

```bash
set -euo pipefail
umask 077
case "$FLEET_ROLE" in
    home)  item=/lib/fleet-backup-work/site/etc/caddy/Caddyfile ;;
    forge) item=/lib/fleet-backup-work/site/etc/forge/Caddyfile ;;
    *) exit 2 ;;
esac
restic snapshots --host "$FLEET_ROLE" --tag fleet
read -rp "Snapshot ID from this list: " id
[[ $id =~ ^[0-9a-f]{8,64}$ ]]
target=$(mktemp -d /mnt/encrypted-scratch/fleet-drill.XXXXXXXX)
restic check
restic restore "$id" --include "$item" --target "$target" --verify
test -s "$target$item"
```

Compare the restored file with a trusted copy from the snapshot date using
`cmp -s`, without printing its contents. A config restore does not prove that
an application can recover. Restore the required application paths from the
**same ID** into a second empty directory. Open a known Paperless document
on home or clone a restored Knot repo and check an LFS object's digest on
forge. Follow the service-specific isolation and key instructions above.

Record the role, repository location (no credentials), snapshot ID and time,
restored item, comparison result, and elapsed recovery time. Remove the
scratch data and credentials. Repeat after a storage or key change. Test the
[off-site copy](offsite.md) separately, with the LAN repository unavailable.

## Verify and maintain

- Check snapshot age, failed timers, and receiver disk space. Alert separately
  if a nightly run is missing. Test a restore after each storage layout change.
- Do pruning with **separate local maintenance access** on the receiver, not
  through the append-only sender account. Review snapshot IDs and a retention
  dry run before deleting snapshots. Keep a third encrypted copy off-site.
- Local fixture test (no hosts or real credentials): `tests/backup-roundtrip`.
  It exercises both usernames, checks restored bytes, and tests deletion denial.

## Optional Backrest recovery console

Both images include the same digest-pinned Backrest Quadlet. Before first
start, confirm the sender uses its own append-only account and the local
port is free. Run `/usr/libexec/fleet/backrest-bootstrap` as root. It
requires an existing repository with snapshots and refuses existing state.
It copies sender credentials; refresh these private copies after rotation.
Retrieve the local admin password from `/etc/backrest/admin-password`
as root. Never share it or add it to the checkout.

Start `backrest.service`. Check that anonymous requests to
`/v1.Backrest/GetConfig` return 401 and the admin can list snapshots.
Check `ss -lnt` and `tailscale serve status`. Choose an unused HTTPS
port, then run `tailscale serve --bg --https=<port> http://127.0.0.1:9898`.
Verify TLS from the tailnet and confirm `tailscale funnel status` shows
tailnet only. Remove only this route with `tailscale serve --https=<port> off`.

Restore only to a new directory under `/restore` (host:
`/var/lib/backrest/restore`). Leave plans and maintenance disabled.
The existing sender owns the backup schedule. Admin access is not read-only.

Open the repository in Backrest's sidebar to browse snapshots created by
the sender. If the list is stale, click **Index Snapshots**. This refreshes
Backrest's local catalog without creating a backup or changing retention.
Ship Quadlets in `/usr/share/containers/systemd`. For a live rollout before
the image update, use `/run/containers/systemd`, never `/etc`.
