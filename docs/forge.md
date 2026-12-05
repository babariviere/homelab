# Forge cutover
The root Containerfile defaults to home for compatibility. `just build-forge`
selects the forge stage. Neither role uses the previous host’s private tree. CI publishes
signed `:candidate` images, not `:latest`, until promotion. During this window
home still tracks its existing production tag; **it won't get new OS builds on
that tag**. After checking the home candidate in a VM, promote its verified
manifest by digest to the existing home-os:latest and resume publishing that tag.
Keep the existing signing identity. Do not copy working trees or signing keys
into the build context.

## Host replacement
1. Keep a working console or recovery medium. Record the current image digest
   and SSH host fingerprint.
   Confirm from `bootc status` that the target is the host being replaced, not home.
2. Verify the forge candidate using the trusted `cosign.pub`:
   `cosign verify --key cosign.pub ghcr.io/babariviere/forge-os@sha256:<digest>`.
   Confirm the same digest is readable from the target. Stop its workloads and
   the old update timers. Stage the **verified digest** with
   `bootc switch ghcr.io/babariviere/forge-os@sha256:<digest>`. Check the
   staged deployment, reboot, reconnect, and confirm the booted digest.
   A digest is intentionally pinned; future updates require another verified switch.
3. After booting the forge image, check LAN DNS,
   Tailscale, SSH, enabled local units, `podman ps -a`, volumes, secrets, and
   mounts. Remove only verified old service data and credentials. A switch
   preserves /var and local configuration. Do not remove SSH host keys, network
   state, /var/lib/containers wholesale, or peer backups. Test rollback **before**
   deleting anything you might need. OS rollback cannot recover application data.
4. Configure [peer backups](backups.md). Do not accept home snapshots on
   the replacement host until cleanup is complete.

## Knot
Pick the permanent public hostname and the account DID. On forge install
`hosts/forge/config.example.toml` as `/etc/knot/config.toml` (0644). Set
hostname, admins, and contact. Replace the example hostnames and contact in
`/etc/forge/Caddyfile` before starting forge-caddy.

**Existing Forge:** before switching images, escrow the current
`/etc/knot/knot.env` outside both hosts. On Forge, run
`sudo bash scripts/import-knot-master-key` from a copy of this checkout.
It imports the existing key without printing it, changing the file, or
replacing a Podman secret. If the file differs from the original single
assignment, stop and review the extra settings before switching.

**New installation:** generate a base64-encoded 32-byte master key
(`openssl rand -base64 32`) in a trusted, private environment and escrow it.
**Restore:** use the original escrowed key, never a new one. To provision
either, supply a protected file in the old single-line format
(`KNOT_MASTER_KEY=<base64>`) to `sudo bash scripts/import-knot-master-key /path/to/file`.

Once `sudo podman secret exists knot-master-key` succeeds and the new
Quadlet is installed, run as root:

```bash
install -d -m 0750 -o 1000 -g 1000 /var/lib/knot{,/repos,/ssh,/secrets,/lfs}
podman pull atcr.io/tangled.org/knot:2
systemctl daemon-reload && systemctl restart knot
```

Keep the old env file for rollback until you verify Knot health, a Git
push and clone, and key recovery from escrow. Then remove the host-local
env file and the previous backup staging copy
(`/var/lib/fleet-backup-work/exports/knot.env`). Older encrypted snapshots
can still contain the key. To roll back, restore the original env file
(root-owned, mode 0600) before starting the old unit.

If the registry denies access, **do not substitute an
unreviewed image**. Authenticate to the registry or build the matching release
from the [upstream recipe](https://tangled.org/tangled.org/knot-docker).
Publish only the knot Git SSH port (2222), not admin SSH. Terminate TLS at a
proxy on forge that forwards to 127.0.0.1:5555 and supports WebSockets and LFS
upload sizes. A proxy on home cannot reach forge's loopback address. Check
`/xrpc/_health` from outside the LAN, register in Tangled Settings → Knots and
test an external Git push and clone. See [Run a knot](https://tangled.org/docs/self-hosting/knot/).

### Preserve subscriber addresses behind Caddy

By default, Knot allows eight event subscriptions per peer IP. If every
connection appears to come from Caddy, new subscribers can get HTTP 503
`Overloaded` even while Git and health checks work.

On Forge, identify the proxy address Knot actually sees. While a subscriber
is connected through Caddy, run as root:

```bash
pid=$(podman inspect --format '{{.State.Pid}}' systemd-knot)
nsenter -t "$pid" -n ss -tn state established '( sport = :5555 )'
```

Check the **Peer Address** column. With Podman port forwarding, it can be
the bridge gateway rather than loopback. In `/etc/knot/config.toml`, enable
the commented `[xrpc]` settings from the example. Replace the example IP
with that single peer address. Keep port 5555 bound to loopback and let
Caddy set `X-Forwarded-For`. Do not trust the whole Podman subnet: other
containers must not be able to supply a client's address.

After restarting Knot, test from outside the LAN. Set `KNOT_HOST` to the
public hostname. For a knot with repo history, this should print the type of
the first replay frame within 10 seconds. An `#info` frame is normal when
the requested cursor predates the replay buffer.

```bash
timeout 10s websocat -1 -u -b --no-close "wss://${KNOT_HOST:?}/xrpc/com.atproto.sync.subscribeRepos?cursor=0" - |
  LC_ALL=C grep -aoE '#(account|identity|commit|sync|info)'
```

Replay checks the subscription path. To verify live indexing, compare the
repo revision on the knot and index after the next push, without a recrawl.

## Repository cutover
Keep GitHub as the build source during bring-up. Create the new reviewed infra
repo on **your** knot, not the default one. For a local checkout, copy its SSH
URL from Clone, then push only reviewed refs:

```bash
git remote add knot '<SSH URL from Clone>'
git push knot main:main    # or: jj git push --remote knot --bookmark main
```

For a GitHub source use the [importer](https://tangled.org/repo/migrate) and
select the saved knot. It copies branches/tags/history, not issues, PRs,
secrets or workflows configured in the forge UI. Never import private host
history into the public repo. Compare branch/tag hashes with `git ls-remote`,
verify LFS files in a clean clone, and keep the original remote until verified.
[Tangled](https://tangled.org/docs/guides/repositories/) does not support a
repo-identity-preserving move between knots. A new copy has a new DID.

## Spindle and PDS
The pinned flake in `hosts/forge/spindle/` builds a **separate NixOS VM**.
The signing key is generated in the guest on first boot. Do not copy it into
the flake. Keep admission closed. Allow up to two concurrent jobs.

Set the spindle hostname, owner DID, and contact email in your deployment copy
of `guest.nix` before building. Use the same spindle hostname in Caddy.

Copy the flake files to `/var/lib/forge-build/spindle` on forge. In a Nix
build container, mount that directory at /work and the dedicated Podman
volume `forge-spindle-nix` at /nix. From /work run
`nix --extra-experimental-features 'nix-command flakes' build --option sandbox false --out-link vm 'path:/work#nixosConfigurations.spindle.config.system.build.vm'`.
Only trusted system builds use this builder, never CI jobs.
Install `spindle-isolation.nft` under /etc/forge and the isolation service
under /etc/systemd/system. The **Forge boot image** ships the spindle Quadlet
and its network under `/usr/share/containers/systemd/`. Never install a
container definition under `/etc`. Before switching an existing host, drain
jobs, stop the old VM cleanly and back up its state. Check for legacy
same-name Quadlets in the administrator directory. Archive them outside the
generator search path during the maintenance window, after confirming the
vendor units are present. A stale local unit takes precedence.

The guest uses the spindle-exe flake and NixOS module, which replace the stock
spindle package. To update it, run `nix flake update spindle-exe` in
`hosts/forge/spindle/`. Its `tangled` input follows the guest's pin.

Create rootful Podman secret `spindle-exe-token` before starting the new
launcher. Use an expiring exe.dev credential restricted to tag `spindle-ci`
and commands `new,ls,ssh,rm`. This tag must be exclusive. Do not copy the
token into the deployment flake, image, workflow, journal or logs. Keep the
same guest disk, hostname, signing key and database. On rollback, reconcile
all exe leases with the original token before disabling the engine.

Run `activate` on forge. The runtime container mounts the build store read-only,
gets /dev/kvm, and publishes 6555 on loopback. Its dedicated bridge blocks
new connections to the host, private networks, and tailnet.

Forge Caddy serves knot and spindle on 443, with TLS-ALPN-01 (port 80 is not
required). Verify both health endpoints with public DNS. Select the spindle in
repository pipeline settings and run a test workflow. Before adding users, test
restoring the guest signing key and database from a consistent guest backup.
Use the existing account PDS; no PDS migration is part of this deployment.

### Completed build cleanup

The daily `forge-build-clean.timer` expires finished `spindle-*` and
`workerbench-*` scratch directories seven days after they enter
`/var/lib/forge-build/completed`. A successful scratch build's final step
is to move its directory into this queue on the same filesystem. First
stop its processes and containers and release its mounts. Never queue a
rollback copy or reuse a queued directory. Leave ongoing builds and the
permanent `spindle/` and `knot/` workspaces outside the queue.

As root, use `install -d -m0700 /var/lib/forge-build/completed` on first
use. Run `bash /etc/forge/forge-build-clean --dry-run` to preview cleanup.
Move a directory back out before expiry to keep it.

### CI caches
The spindle VM stores workflow archives and Nix builds separately. Attic
listens on guest loopback only. Spindle issues credentials scoped to each
repository; workflow VMs use its cache proxy. The RSA key stays on the
guest disk. Keep that disk when replacing the VM generation.

For NixOS activation, check the app workflow log: a cold build says
`building NixOS config from user config`. After a successful upload,
the next matching run should say `realizing cached NixOS config`.
The Attic limit counts uncompressed NARs, not filesystem usage. Leave
space for SQLite, uploads in progress, and workflow archives.

The spindle bridge uses automatic address allocation for new installations.
To preserve an existing subnet on rebuild, keep its `Subnet=` in a host-local
Quadlet network drop-in. Leave the bridge interface and isolation rules intact.
