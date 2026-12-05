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
