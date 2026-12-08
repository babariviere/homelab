# Tranquil PDS on Home

The public hostname routes through Home's existing Cloudflare Tunnel to
Tranquil on port 3000. No new host ports, UniFi rules, or Forge routes.
Only the app and PostgreSQL share the private database network. The Home
image contains the units, not the live hostname, tunnel route, or secrets.
Setup below does **not** move an identity.

The Home image includes [goat](https://github.com/bluesky-social/goat),
the AT Protocol CLI. Run `goat --version` to check the installed version.

## Web frontend

The Home image builds [tranquil-frontend](https://tangled.org/babariviere.com/tranquil-frontend)
from a pinned archive. Keep its revision and archive checksum pinned in `Containerfile`; verify compatibility when bumping the server. The Quadlet mounts
the built files read-only from `/usr/share/tranquil-pds/frontend`. Node and
pnpm run only in the build stage.

The Home build also compiles Tranquil from the pinned
[v0.10.0 source](https://tangled.org/tranquil.farm/tranquil-pds/archive/fbfaf64198c9a5d404d99098091a2fac1778ad52.tar.gz)
with the [collection counts patch](../hosts/home/build/tranquil-collection-counts.patch).
The authenticated `com.atproto.server.checkAccountStatus` response includes
`collectionCounts` on PostgreSQL. The query groups only the caller's indexed
records. The frontend reads the existing `indexedRecords` field for the
total, even on an unpatched PDS. The local patch adds no schema changes or extra ports. Upstream v0.10.0 does run PostgreSQL migrations at startup.
The [Containerfile](../Containerfile) contains the build instructions. The
binary mounts read-only and overrides the entrypoint of the existing Debian 13 runtime image.

### Server dependency review

The Home build also [patches the server lockfile](../hosts/home/build/tranquil-security-lock.patch).
The Linux default-feature dependency tree includes SMTP transport and TLS
in `lettre`, `url`, and bundled SQLite in `libsqlite3-sys`. Tranquil uses
`lettre` to send mail. The lock patch selects `lettre` 0.11.24 and `url`
2.5.9 without changing the configured backends. It changes the mounted
server binary, **not** the preloaded upstream image.

SQLite remains pinned through SQLx. Home uses PostgreSQL, but the
reference import code can read SQLite files. Do not import untrusted
database/WAL pairs. Track [RUSTSEC-2026-0459](https://rustsec.org/advisories/RUSTSEC-2026-0459.html)
until upstream ships a compatible fixed build. Check the actual feature
tree on each source bump, after applying both patches:

```bash
cargo tree --locked -p tranquil-server -e normal --target x86_64-unknown-linux-gnu \
  --prefix none --format '{p} features={f}' | grep -E '^(lettre|url|libsqlite3-sys) v' | sort -u
```

### Boot and rollback

Use the booted image's Quadlet for the fleet binary, frontend and
`DNSOption=single-request-reopen`. Check the generated service after a
daemon reload. The entrypoint should end in `tranquil-pds-fleet`,
`FRONTEND_DIR` should point to the mounted image directory, and the DNS
option must be present. The healthcheck uses the same mounted binary. Check
the public homepage, OAuth client metadata and `describeServer`.

Do not copy the legacy frontend mounts or resolver drop-in into a new
deployment. Leave the rollback deployment's own `/etc` and the old
`/var/usrlocal/share/tranquil-ui` assets intact. A daemon reload does
not change mounts in a running container.

The image sets `RUST_LOG=info`. For an image without this setting,
use `RUST_LOG=info` in the existing root-only site file rather than a
Quadlet drop-in. Remove that fallback after booting an image with the
logging default. Keep private network drop-ins in place.

Before starting v0.10.0, verify a matching pre-upgrade backup of PostgreSQL and blobs in isolation. An OS rollback alone does not undo the database migrations; do not start v0.9.1 against the upgraded database. If recovery is required, restore the pre-upgrade database and blobs together before starting the old service.

## One owner, one account

The Quadlet requires an invite from first boot. Reserve the bootstrap
invite for migrating your existing DID. Do not register a new account
first, enable SSO signup, or issue additional invites. This is an
admission policy, not a hard limit of one account. The PDS still needs
to be publicly reachable by clients and relays.

## Provision Home

Use the reviewed Home image containing both the Quadlets and the updated
backup sender. A published candidate is not a running deployment. Confirm
the booted digest and inspect `systemctl cat tranquil-pds tranquil-db`.
On Home, in a root shell:

1. Preload the [pinned Tranquil runtime image](https://atcr.io/r/tranquil.farm/tranquil-pds?tag=v0.9.1).
   Install the [ATCR credential helper](https://tangled.org/evan.jarrett.net/at-container-registry/tags/v0.1.4)
   on Home's root PATH. Merge `"atcr.io": "atcr"` into the `credHelpers`
   object in `/root/.docker/config.json`; preserve all other entries.
   Run the helper login below and approve Home's device in your browser.
   On a headless server, open the displayed URL on your workstation.
   Keep the code in your terminal, not in chat or logs.
   Preloading lets the service start after
   reboot without a registry credential. Do not substitute `:latest`.

   ```bash
   units=/usr/share/containers/systemd/tranquil-pds
   docker-credential-atcr login atcr.io
   podman pull "$(sed -n 's/^Image=//p' "$units/tranquil-pds.container")"
   podman pull "$(sed -n 's/^Image=//p' "$units/tranquil-db.container")"
   ```

2. In your password manager, save four independent random 64-character hex
   values: the database password, master key, JWT secret, and DPoP secret.
   Also save the SMTP relay credential. **On restore use the originals.**
   In Bash, with tracing off, paste the values at hidden prompts. This
   creates rootful Podman secrets; it does not print or replace them.

   ```bash
   (
     set -eu
     set +x
     for key in db-password master-key jwt-secret dpop-secret smtp-password; do
       read -rsp "Value for tranquil-$key: " value; printf '\n'
       test -n "$value"
       if [[ $key != smtp-password ]]; then [[ $value =~ ^[[:xdigit:]]{64}$ ]]; fi
       printf '%s' "$value" | podman secret create "tranquil-$key" -
       if [[ $key = db-password ]]; then
         printf 'postgresql://tranquil_pds:%s@tranquil-db:5432/pds' "$value" |
           podman secret create tranquil-database-url -
       fi
     done
   )
   ```

3. Install `site.env.example` from the units directory as a **new**
   `/etc/tranquil-pds/site.env` (parent 0700, file 0600). Set the PDS
   hostname (no scheme), operator and sender addresses, and SMTP settings.
   Use a verified sending domain. Keep the verification gate enabled.
   This file opts the DB, PDS, and Home backup into service. Start them
   with `systemctl start tranquil-pds`. Check `podman healthcheck run
   tranquil-pds`. The current process logs the first invite code while
   there are no accounts; treat it as a secret.

## Add the tunnel route

Back up Home's active `/etc/cloudflared/config.yml`. Add just the PDS
hostname stanza from `hosts/home/quadlets/cloudflared/config.yml.example` **above**
the final 404. Preserve the existing routes, tunnel UUID and credentials.
Point the proxied DNS record for this exact hostname at the existing
`<tunnel-uuid>.cfargotunnel.com`, not at the WAN IP. Leave the account
handle's DNS and the UniFi forwards alone. No wildcard is needed for an
existing custom handle verified separately by DNS.

Restart `cloudflared.service` to apply the host-local configuration and
join the new network. From outside the LAN, check the existing routes
still work and run:

```bash
curl -fsS "https://${PDS_HOSTNAME:?}/xrpc/com.atproto.server.describeServer" |
  jq -e '.inviteCodeRequired == true'
```

Do not put the PDS behind Cloudflare Access or a browser challenge. For
a rehearsal with a spare DID, use a separate staging instance, not the
production bootstrap invite. For the real move, use a stepwise migration:
import your repo and blobs and verify email while Eurosky still hosts the
active identity. Check the import through the tunnel (Cloudflare limits
upload size). Back up and restore that imported data before switching the DID.

## Storage and backups

Budget **5 GiB free on Home** as a starting allowance for a small personal
account, not a limit. The PDS stores local accounts, not the whole relay.
Media often dominates growth. Repo export size excludes blobs, PostgreSQL
indexes and WAL. Check usage after import:

```bash
du -sh /var/lib/tranquil-pds/{postgres,blobs}
df -h /var/lib/tranquil-pds
```

On Forge, allow space for the first backup plus changed database pages,
WAL and new media over the retention period. Check both the receiver's
free disk and repo quota. On Home confirm the backup client targets the
**Forge** receiver, run `systemctl start fleet-backup.service`, then follow
the [isolated restore drill](backups.md#optional-tranquil-pds-home-only)
using that snapshot ID. Escrow secrets and the restic password separately.
Require a successful restore and an active nightly timer before cutover.

## Move the account separately

Export the Eurosky repo, blobs and private preferences. Confirm access
to the source account email and an offline PLC recovery key. Use the
[account migration flow](https://atproto.com/guides/account-migration)
for the **existing DID**, not regular signup. Check record counts and
missing blobs before authorizing the identity change. Afterwards, verify
the handle still resolves to that DID, the DID points to this PDS, and
Tangled and Piper can sign in and write. Publish a record with media and
check that another account can see it. Run a fresh backup to Forge.
Don't delete the Eurosky account during cutover.

Before that identity change you can stop the new services and remove
only the PDS tunnel route and its DNS record. After the change, reverting
DNS or rolling back the OS does **not** migrate the account back.
