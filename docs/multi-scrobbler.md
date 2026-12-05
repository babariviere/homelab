# Live Spotify scrobbling on Home

Multi-Scrobbler reads Spotify and writes each play directly to
`fm.teal.feed.play` and `app.rocksky.scrobble` on the owner's PDS.
Keep Rocksky's Teal mirror off. Keep Spotify backlog processing off.
Historical imports are separate. A “now playing” status is not a play record.

The private dashboard binds to loopback. From your workstation, run
`ssh -o StrictHostKeyChecking=yes -N -L 127.0.0.1:9078:127.0.0.1:9078 home`,
then open <http://127.0.0.1:9078/>. Set a dashboard password.
Keep both Spotify app callbacks registered; Multi-Scrobbler uses
`http://127.0.0.1:9078/callback`.

The Quadlet reads `SPOTIFY_CLIENT_ID` from the root-owned, mode-0600
`/etc/multi-scrobbler/spotify.env`. It uses the existing
`piper-spotify-client-secret` Podman secret and a dedicated PDS app
password in `multi-scrobbler-atproto`. Do not use the account password.
Keep dashboard state in `/var/lib/multi-scrobbler`.

## Local PDS route

On Home, add the port 8443 listener from the
[example Caddyfile](../hosts/home/quadlets/caddy/Caddyfile.example) to
`/etc/caddy/Caddyfile`. Use the real PDS hostname in its host matcher.
Caddy serves its existing wildcard certificate and forwards to
`tranquil-pds:3000`. Do not publish port 8443 or change public DNS.
The public PDS endpoint still uses the tunnel.

The Node preload in `/etc/multi-scrobbler/local-pds.cjs` routes requests
for the exact PDS origin to `caddy:8443`. It keeps the original Host and
verifies the certificate for the PDS hostname. Spotify, identity discovery
and other origins keep their normal routes. Both the client and proxy
allow ten minutes for response headers: Tranquil can take several minutes
to produce the first byte of a full repository archive.

After updating Caddy or Multi-Scrobbler, run `sudo tests/home-local-pds`
on Home. For an end-to-end check, look for `Sync complete` for both Teal
and Rocksky after a full mirror pass. Do not start a play import.

To revert the route, clear `NODE_OPTIONS` in a later Multi-Scrobbler
Quadlet drop-in, run `systemctl daemon-reload` and restart only
`multi-scrobbler.service`. This restores the public route. It does not
delete play history or change either writer.

## Rollback

1. Pause playback. Stop Multi-Scrobbler before starting Piper.
2. To keep the rollback across boots, mask `multi-scrobbler.service`.
   For interactive authorization, [restore the rollback proxy route](../hosts/home/INGRESS.md) first.
   Unmask `piper.service` on Home, then start it. The image's Piper
   unit is manual-only; for an extended rollback add a local Quadlet
   install target for Piper. Keep its credentials, callback and volume.
3. Piper writes to Teal only. Do not start a historical import to test
   either service. To switch back, stop and mask Piper before unmasking
   and starting Multi-Scrobbler.
