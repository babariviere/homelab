# Spotify to teal.fm on ducky

1. Create a Web API app in the [Spotify developer dashboard](https://developer.spotify.com/dashboard)
   with your Premium account. Set its redirect URI to exactly
   `https://piper.babariviere.com/callback/spotify`. Save the client ID and secret.
2. On a trusted machine, run `goat key generate -t P-256` with the
   [AT Protocol CLI](https://github.com/bluesky-social/indigo/tree/main/cmd/goat).
   Keep the **Secret Key (Multibase Syntax)** for Piper's OAuth client.
3. On ducky, create a private directory with `sudo install -d -m 0700 /etc/piper`.
   Use `sudoedit /etc/piper/credentials.env` and set these four lines.
   Replace every placeholder, then run `sudo chmod 0600 /etc/piper/credentials.env`.
   Keep the key and its ID stable. Do not commit this file.

   ```dotenv
   SPOTIFY_CLIENT_ID=<Spotify client ID>
   SPOTIFY_CLIENT_SECRET=<Spotify client secret>
   ATPROTO_CLIENT_SECRET_KEY=<multibase secret key>
   ATPROTO_CLIENT_SECRET_KEY_ID=<unique persistent ID, e.g. current Unix timestamp>
   ```

4. Deploy the home image containing this change. If it already booted before
   credentials existed, run `sudo systemctl start piper.service`.
   On the machine authorized to manage the existing Cloudflare tunnel, run
   `cloudflared tunnel route dns home-os piper.babariviere.com`.
   No inbound port or forge change is needed.
5. Check that `https://piper.babariviere.com/oauth-client-metadata.json`
   returns JSON from outside your LAN. Open the site, sign in as
   `babariviere.com` (the only allowed DID), then link Spotify. Play a full
   track and check teal.fm for the published play. Listening history is public.

Piper stores SQLite state and sessions in the rootful Podman volume
`piper-data`. Treat backups as secrets. For startup failures, check
`sudo journalctl -u piper.service -b`.
