# Off-site restic receiver

This receiver accepts HTTPS on the host's Tailscale IPv4 address, TCP 8586.
It neither runs a sender nor changes the LAN receiver on TCP 8585. Use new
repositories and credentials. Do not mount incoming data in any sender.

| Receiver | Sender username | URL path |
|---|---|---|
| Home | `hezflix` | `/hezflix/` |
| Hezflix | `home` | `/home/` |
| Hezflix | `forge` | `/forge/` |

## Restrict the network first

Assign a distinct, admin-owned device tag to each of the three nodes. Do not
allow users or CI to assign the tags. The following Tailscale policy fragment
grants only the required flows. Review the **whole** policy: grants and ACLs
add permissions. Remove overlapping allows, including a default allow-all.

```json
"grants": [
  {"src":["tag:home","tag:forge"], "dst":["tag:hezflix"], "ip":["tcp:8586"]},
  {"src":["tag:hezflix"], "dst":["tag:home"], "ip":["tcp:8586"]}
]
```

Add policy tests for those three allowed flows and denial from an ordinary
tailnet device. Restrict host ingress on 8586 to tailscale0 and the listed
peers' tailnet IPs; deny it on all other interfaces, including LAN. Do not
publish through Caddy, Funnel, a tunnel or a router port-forward. This unit
needs kernel Tailscale networking. It reads the single IPv4 address directly
from tailscale0. A missing interface or address is a startup error; no bind
address or port comes from an environment file.

## Provision while stopped

1. Mount dedicated, capacity-limited storage at **/var/mnt/fleet-tailnet**
   persistently (for example by filesystem UUID in fstab). Check
   `findmnt --mountpoint /var/mnt/fleet-tailnet` against the intended source.
   Only then create its `repos` directory, root-owned, mode 0700. Never
   create a fallback `repos` under the unmounted directory. The unit orders
   itself after the mount and checks the exact mountpoint before starting.
2. Set a hard filesystem/dataset quota for each source tree under `repos`,
   or allocate dedicated bounded space per source. Set hard limits before
   accepting uploads. Leave free space for filesystem overhead and owner
   maintenance. Monitor quota usage, free bytes and inodes. A rest-server
   limit applies per repository; a user can create multiple subrepositories.
3. Create `/etc/fleet-tailnet-receiver` as root, mode 0700. Keep the files
   below root-owned, mode 0600. Write a positive decimal byte count (no
   suffix) into `max-size` below the storage limit. Use a distinct TLS key
   (`key.pem`) and certificate chain (`cert.pem`) valid for the tailnet
   IP or DNS name in the sender URL. Distribute only the trusted CA or
   self-signed public certificate over a verified channel. Use TLS 1.3 and
   certificate verification even inside the encrypted tailnet.
4. In that directory create `htpasswd` with `htpasswd -Bc htpasswd USER`
   for the **first** source, then `htpasswd -B htpasswd USER` for each
   additional source. Use the table above. Use a unique random transport
   password per account, different from the repository encryption password.
   The receiver enforces authenticated private paths and append-only mode.
5. Create the empty `/etc/fleet-tailnet-receiver/enabled` file **last**.
   Without it, boot and Hezflix Quadlet sync skip this receiver. Run
   `systemctl daemon-reload` and `systemctl start fleet-tailnet-receiver`.
   Inspect `ss -lnt 'sport = :8586'`: expect exactly the tailnet IPv4, not
   a wildcard, LAN address or IPv6 listener. Restart after config rotation
   or a Tailscale address change. To opt out, remove the marker and stop
   the service (removing the marker alone does not stop a running service).
6. From a permitted source use `rest:https://<tailnet-name>:8586/<user>/`
   with its CA and HTTP credentials. Confirm an unauthenticated request is
   rejected, another user's repository is denied, and a disallowed node
   cannot connect. Monitor failed runs and the newest snapshot per source.

### Home storage example (Btrfs)

Use a new subvolume on the existing Btrfs filesystem, not the LAN receiver
subvolume. From an administrative mount of the filesystem top level, create
`@fleet-tailnet` with `btrfs subvolume create`. Example persistent mount
(replace UUID, preserve applicable filesystem options):

```fstab
UUID=<btrfs-uuid> /var/mnt/fleet-tailnet btrfs subvol=@fleet-tailnet,nofail 0 0
```

Mount it and verify `findmnt -no SOURCE,FSROOT --mountpoint
/var/mnt/fleet-tailnet`. With qgroup accounting active, set
`btrfs qgroup limit <hard-limit> /var/mnt/fleet-tailnet`. Check the
referenced-byte limit with `btrfs qgroup show -r /var/mnt/fleet-tailnet`.
If quotas are disabled, schedule enabling them and wait for the accounting
rescan before use. Do not opt in with an unset limit or inconsistent
accounting. Keep `repos/hezflix` an ordinary directory inside this subvolume.

## Owner maintenance

Append-only senders cannot prune. Do not grant the automated sender host
access or expose a second REST endpoint. The data owner keeps the restic
encryption password and escrow copy, not the storage host operator.

For maintenance, arrange separate **owner-only** access from a trusted
workstation. For example, provision a temporary SFTP-only account confined
to this source's repository, with filesystem write access, no forwarding,
and a separate SSH key never installed on the sender. Restrict its network
grant and firewall rule to the owner's workstation and verify the host key.
Where labeling or permissions prevent SFTP, use an owner-controlled offline
maintenance mount instead. Do not give the receiver operator the password.

Coordinate downtime with all senders and stop the receiver. Confirm the
mount source and quota. On the workstation point restic at the source's
maintenance repository (for example `sftp:maintenance:/repo` in the
restricted SFTP view), with the owner's local password file. Inspect
snapshot dates, hosts and IDs against trusted backup records (a compromised sender can create bogus snapshots).
Run `restic check` and preview the intended retention with `restic forget
--dry-run` and explicit retention options. Review and approve removals
before running forget and prune. Keep a verified independent recovery copy.
Check the repository and remaining space, revoke maintenance access,
restart the receiver, then verify the next sender snapshot. Never relax
append-only mode to perform pruning.

Sender setup: [off-site backups](offsite.md).
