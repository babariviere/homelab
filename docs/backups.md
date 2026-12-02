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
Forge captures knot data, config, its master key, and the spindle VM directory.
The Btrfs snapshot captures the running VM disk as if power had been cut.
Restore the disk into an isolated directory; rebuild the VM from the matching
pinned flake. Never run two copies with the same signing key on the network.
For an offline check, run `qemu-img check` on the restored qcow2. Convert a
scratch copy to raw, replay its ext4 journal, and extract the spindle database
(including WAL if present) and signing key. Run SQLite `PRAGMA integrity_check`
and compare the recovered key's public point with the live DID document. Keep
the scratch directory root-only and delete it afterwards. This is not a full-host
backup. Keep an independent inventory and offline copies of Podman secrets,
signing keys, and recovery credentials. No personal PDS is hosted here.

## Verify and maintain

- On the sender: `restic check`, then `restic restore latest --target <empty-dir>`.
  Restore an application in an isolated environment. Check an actual document
  on home and clone a restored knot repo with LFS on forge.
- Check snapshot age, failed timers, and receiver disk space. Alert separately
  if a nightly run is missing. Test a restore after each storage layout change.
- Do pruning with **separate local maintenance access** on the receiver, not
  through the append-only sender account. Review snapshot IDs and a retention
  dry run before deleting snapshots. Keep a third encrypted copy off-site.
- Local fixture test (no hosts or real credentials): `tests/backup-roundtrip`.
  It exercises both usernames, checks restored bytes, and tests deletion denial.
