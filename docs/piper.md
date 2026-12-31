# Piper: Spotify to teal.fm

Piper is Home's default Spotify scrobbler. Caddy routes its exact hostname to
port 8080 on the private Piper network.

## Before upgrading an existing home host

Stop the previous scrobbler before Piper starts to avoid duplicate plays.
Check for a host-local Piper service mask and remove it when ready.
Update the host-local Caddy config from the [ingress examples](../hosts/home/INGRESS.md).
Keep existing Piper env files, Podman secrets and the database volume.

### v0.4.0 volume ownership cutover

Do not promote this image unattended on an existing host. Coordinate the
cutover with the bootc updater so the old container cannot restart after
ownership changes. The new image needs UID/GID `1000:1000` on `/db`.

1. Record the running image and volume ownership. Confirm the named volume
   is dedicated to Piper and check for symlinks or nested mounts before any
   recursive ownership change. Stop Piper and confirm the container is down.
2. Save the whole stopped volume, including any SQLite sidecars, outside the
   volume with root-only access. Verify a separate copy of the snapshot with
   SQLite `PRAGMA integrity_check` before changing the live volume.
3. Set the dedicated volume directory and its contents to `1000:1000`.
   Start the new pinned image. Check the service, public OAuth metadata, and
   a new scrobble before re-enabling unattended updates.
4. If cutover fails, stop the new container. Restore the verified pre-upgrade
   snapshot, including its previous ownership, and boot or start the old
   pinned image. Do not copy a new-version WAL over the restored database.
   Writes after the snapshot are not included in this rollback.

### Older installations with secrets in credentials.env

Before starting the new unit, migrate the **existing** values to the
host's rootful Podman store. Do not generate a new signing key. Keep a
protected backup for rollback. Use a trusted terminal and paste the raw
values at the hidden prompts (not the variable names or shell quotes):

```bash
sudo -v
(
  set -e
  set +x
  for name in piper-atproto-signing-key piper-spotify-client-secret; do
    read -rsp "Value for $name: " value; printf '\n'
    test -n "$value"
    printf '%s' "$value" | sudo podman secret create "$name" -
  done
)
```

Use `ATPROTO_CLIENT_SECRET_KEY` for the first prompt and
`SPOTIFY_CLIENT_SECRET` for the second. After both secrets exist, remove
only those two assignments from `/etc/piper/credentials.env`. Keep
`SPOTIFY_CLIENT_ID` and `ATPROTO_CLIENT_SECRET_KEY_ID` unchanged,
root-owned and mode 0600. Recreate the container with the new unit to
pick up the secrets. For rollback to the old unit, restore the protected
env file as well.

Create `/etc/piper/site.env` from the five site URLs in the
previous Piper Quadlet. Use bare `KEY=value` lines, without the Quadlet's
`Environment=` prefix. Example (replace the hostname):

```dotenv
SERVER_ROOT_URL=https://piper.example.org
CALLBACK_SPOTIFY=https://piper.example.org/callback/spotify
ATPROTO_CLIENT_ID=https://piper.example.org/oauth-client-metadata.json
ATPROTO_METADATA_URL=https://piper.example.org/oauth-client-metadata.json
ATPROTO_CALLBACK_URL=https://piper.example.org/callback/atproto
```

The Quadlet pins sign-in to the DID for `babariviere.com`. Remove any old
`ALLOWED_DIDS` line from `site.env` when switching to this Quadlet.
The service requires both env files. Keep the existing signing key, key ID
and `piper-data` volume.

### Related home services

Before switching images, copy the active files from the **old** image's
`/usr/share/containers/systemd/` tree to these persistent host paths.
Create parent directories as needed; keep the files readable by their
containers. Do not copy deployment values back into the repository.

| Old relative path | New absolute path |
| --- | --- |
| `caddy/Caddyfile` | `/etc/caddy/Caddyfile` |
| `libook/config.toml` | `/etc/libook/config.toml` |

For new installations, adapt the corresponding `hosts/home/quadlets/**/*.example`
files. Limit Caddy routes to the intended hostnames. Keep libook's trusted
proxies restricted to its actual ingress proxy or the existing dedicated
ingress subnet. Do not substitute all private ranges. Leave the example's
empty list until the proxy is known.

New Podman networks use automatic address allocation. To preserve old
address assignments, copy the old `Subnet=` and `Gateway=` settings under
`[Network]` in `/etc/containers/systemd/NAME.network.d/site.conf` for each
of caddy, libook, paperless and suwayomi. Existing networks need not be
deleted. Keep libook's trusted proxies restricted to its actual ingress
proxy or the existing dedicated ingress subnet. Do not substitute all
private ranges. Leave the example's empty list until the proxy is known.

## First-time Piper setup

1. Create a Web API app in the [Spotify developer dashboard](https://developer.spotify.com/dashboard)
   using a Premium account. Set its redirect URI to the exact
   `CALLBACK_SPOTIFY` value.
2. On the host, create a private directory (`sudo install -d -m 0700 /etc/piper`)
   and the site file above. Run `sudo scripts/piper-spotify-credentials --on-host`
   there, or run the wizard from a workstation with `PIPER_SSH` set to the
   intended SSH destination. It saves the ID in `credentials.env` and the secret in rootful Podman.
3. Generate a P-256 key on a trusted machine with
   [goat](https://github.com/bluesky-social/indigo/tree/main/cmd/goat)
   (`goat key generate -t P-256`). Store the Secret Key in Multibase Syntax as
   `piper-atproto-signing-key` using the hidden-input procedure above
   with only that name in the loop. Add a stable key identifier as
   `ATPROTO_CLIENT_SECRET_KEY_ID=value` in `/etc/piper/credentials.env`. Keep the file root-owned, mode 0600.
4. Configure the public hostname in your tunnel and route its DNS record
   to that tunnel. After deployment, start `piper.service` if needed.
   From outside your LAN, check that the metadata URL returns JSON.
   Sign in with an allowed account, link Spotify and play a full track.
   Listening history published to teal.fm is public.

Piper stores SQLite state and sessions in the rootful Podman volume
`piper-data`. Treat backups as secrets. For startup failures, check
`sudo journalctl -u piper.service -b`.
