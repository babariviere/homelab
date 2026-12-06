# Forge cutover
The root Containerfile defaults to home for compatibility. `just build-forge`
selects the forge stage. Neither role uses the previous host’s private tree. CI
signs each role's candidate digest before publishing the same digest as
`:latest`. Both hosts track their role's `:latest` tag for automatic updates.
Keep the existing signing identity. Do not copy working trees or signing keys
into the build context.

## Update trust and legacy migration (both hosts)

Protect the signing workflow before trusting unattended promotion. Require
review on `main` (especially changes to workflows, the trust policy and
`cosign.pub`), require passing checks, and restrict bypass and package-write
access. The GitHub API reported `main.protected=false` and no matching branch
rules on 2026-12-05. A workflow cannot enforce those repository settings.

Main CI pushes a candidate, signs its registry digest with the existing key,
and verifies it with the reviewed public key. Cosign 2.6.6 uses simple-signing
attachments, not the Cosign 3 default bundle format. Skopeo must accept the
signature under the same repository rule as the host before it copies the
manifest to `:latest`. CI checks the resulting tag digest. A failed gate does
not authorize a manual retag. Neither signature proves freedom from known
vulnerabilities. The policy does not stop replay of older signed images.

The OS ships a containers/image policy for the two OS repositories and
Home Caddy only. It keeps existing Docker pull rules for unrelated images.
The update service refuses a legacy origin without enforced verification,
or a stale policy. Installing a new image alone does **not** convert an old
bootc origin. Before publishing to the live tags, arrange a maintenance
window and stop the old unattended timers. An old boot cannot enforce rules
that it has not received yet.

1. Keep console access, recovery media, the current booted and rollback
   digests, SSH fingerprints, and backups. Record the tracked role and any
   staged deployment with `bootc status --format json`. Stop
   `bootc-fetch-apply-updates.timer` and wait for any active update service
   to finish. Do not reboot into an unexpected staged deployment.
2. Publish and verify the **signed Caddy candidate first**. Require the Home
   release to bind `ghcr.io/babariviere/caddy@sha256:…` to that verified digest.
   Do not release a Home OS image whose bound Quadlet still uses `:latest`.
   bootc 1.17.1 can skip the pull when that name exists locally, even if it
   names an older unsigned image. Advancing Caddy's tag alone does not update
   a digest-bound Home release. Publish a new Home OS candidate for that.
3. Bootstrap the policy **on the currently booted OS**, before switching.
   Use a reviewed checkout and independently authenticate the public key's
   fingerprint. As root, back up `/etc/containers` to protected storage. Check for local or root-user policy overrides,
   registry mirrors and conflicting registries.d entries. Resolve conflicts;
   do not relax an existing signature requirement. From the checkout:

   ```bash
   set -e
   share=common/root/usr/share/fleet
   policy=/etc/containers/policy.json
   base=$policy
   test -f "$base" || base=/usr/share/containers/policy.json
   install -d /etc/containers/registries.d
   tmp=$(mktemp /etc/containers/.fleet-policy.XXXXXX)
   # The old deployment does not yet have the immutable /usr public key.
   set -o pipefail
   jq -e -f "$share/policy.jq" "$base" |
     jq --arg pub "$(base64 -w0 cosign.pub)" '
       .transports.docker |= with_entries(
         if .value[0].keyPath == "/usr/share/fleet/cosign.pub"
         then .value[0] |= (del(.keyPath) | .keyData=$pub) else . end)' >"$tmp"
   "$share/check-registries" "$share/fleet.yaml" /etc/containers/registries.d
   install -m0644 "$share/fleet.yaml" /etc/containers/registries.d/fleet.yaml
   chmod 0644 "$tmp"
   mv "$tmp" "$policy"
   ```

4. Resolve the intended role's `:latest` digest. Use the complete
   `sha256:...` from the successful promotion summary and compare with
   `skopeo inspect --raw docker://"$repo:latest" | sha256sum`, where
   `repo=ghcr.io/babariviere/forge-os` (or `home-os`). As root, check
   the actual policy with `podman pull --policy=always "$repo@$digest"`.
   On Home, read the Caddy reference from the bound Quadlet in **that OS
   candidate**, not from the current Caddy tag. Confirm it matches the
   signed digest selected for that Home release, then run
   `podman pull --policy=always "$caddy_ref"` under the host signature policy.
   Stop if either check fails. Do not disable signature verification.
5. Run `bootc switch --enforce-container-sigpolicy "$repo:latest"`. Compare
   `.status.staged.image.imageDigest` to the verified digest. Check
   `.spec.image.signature == "containerPolicy"` and the tracked image name.
   **Do not reboot on a mismatch.** Review any tag change before staging
   again. Reboot only during the approved window. Confirm the booted digest,
   SSH access and application health. Compare the authenticated bootstrap
   public key with `/usr/share/fleet/cosign.pub`. Then run
   `/usr/libexec/fleet-install-trust` to replace the inline bootstrap key
   with the immutable key path, preserving unrelated policy rules. Run `/usr/libexec/fleet-require-trust`
   before enabling and starting `bootc-fetch-apply-updates.timer`. Check
   the timer and service journal. If the guard fails, inspect the merged
   policy, key, and origin. Never bypass it.
6. If staging fails, stay on the running deployment with timers stopped.
   If a boot fails, select the known-good deployment at the console or use
   `bootc rollback` and reboot after checking the rollback entry. A legacy
   rollback can also restore a legacy update path. Keep its timer stopped
   and repeat bootstrap before resuming updates.

## Host replacement
On an existing Forge, run `sudo bash hosts/forge/retire-quadlet-shadows`
from a reviewed checkout to remove redundant Caddy and backup receiver
Quadlets. The script compares each file with the **booted image**, not the
checkout. It stops on local differences, keeps root-only rollback copies,
and verifies the generated services and boot links after a daemon reload.
It does not restart containers. Keep site-specific subnet drop-ins, Caddy
configuration, and receiver settings on the host. This cleanup does not
migrate bootc trust or backport receiver hardening to the old image.

1. Confirm the target hostname and SSH fingerprint, not just its role label.
2. Follow the trust migration above for the Forge repository.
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
podman pull "$(awk -F= '/^Image=/{print $2}' /usr/share/containers/systemd/knot.container)"
systemctl daemon-reload && systemctl restart knot
```

Keep the old env file for rollback until you verify Knot health, a Git
push and clone, and key recovery from escrow. Then remove the host-local
env file and the previous backup staging copy
(`/var/lib/fleet-backup-work/exports/knot.env`). Older encrypted snapshots
can still contain the key. To roll back, restore the original env file
(root-owned, mode 0600) before starting the old unit.

For the release pin and how to obtain a patched build, see
[Knot release review](../hosts/forge/maintenance.md#knot-release-review).
If the registry denies access, **do not substitute an
unreviewed image**. Authentication grants pull access, not a security fix.
For GHSA-35g8-35p8-c8fw, use the reviewed patched fallback or verify a
fixed upstream build before rollout.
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
See [Spindle maintenance](../hosts/forge/maintenance.md#spindle-maintenance)
for the guest lock update and required site egress allowlist.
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
