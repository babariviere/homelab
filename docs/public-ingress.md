# Retire Cloudflare Tunnel, not Cloudflare DNS

Keep the current zone and nameservers. Keep the existing tunnel and its DNS
records as the rollback path until each service passes from outside the LAN.

## Stage on Home without moving traffic

1. Copy `hosts/home/quadlets/caddy/Caddyfile.public.example` to
   `/etc/caddy-public/Caddyfile`. Substitute the existing public hostnames and
   Forge's LAN address. Create `/etc/caddy-public/sites` for optional sites.
   Do not copy the existing private wildcard into this listener.
2. Copy `caddy-public.container.example` from the same directory into
   `/etc/containers/systemd/caddy-public.container`. Use the exact pinned
   `Image=` reference from Home's installed `caddy.container`. Confirm all four
   Podman networks already exist; Indigo's network is host-local. Reuse Home's
   existing Cloudflare DNS secret, without copying its value into a file.
3. Run `systemctl daemon-reload` and `systemctl start caddy-public`. The template
   is manual-start only and binds loopback on port 18443. Once DNS-01 issuance
   completes, verify each HTTPS hostname without `-k`, for example:

   ```sh
   host=pds.example.org
   curl --connect-to "$host:443:127.0.0.1:18443" "https://$host/xrpc/_health"
   ```

   Check that a private TLS name is refused and a public TLS name with a
   mismatched private Host header returns 421. Test the full PDS repo export,
   not just health or `listRecords`. The first Home preflight returned all
   five staged sites over trusted TLS; the full CAR also passed through the
   temporary test listener. These were local checks, not WAN acceptance tests.

libook uses a separate DNS zone. To let Home renew its certificate with the
existing DNS credential, create a DNS-only `_acme-challenge` CNAME in that
zone pointing to a dedicated `_acme-challenge` name in the zone Caddy can edit.
Set the same target in `dns_challenge_override_domain` using
`hosts/home/quadlets/caddy/libook.caddy.example` and install the rendered file
as `/etc/caddy-public/sites/libook.caddy`. Leave its traffic on the tunnel
until trusted HTTPS works directly through the WAN. Keep its hostname unchanged
for clients. Piper's
Spotify callback and the Indigo and PDS OAuth URLs must also stay unchanged.

## Prepare the forwarding target

Add a second `PublishPort` mapping to the public Quadlet, using only Home's
Servers VLAN address: `PublishPort=<home-lan-ip>:18443:443/tcp`. Keep the
loopback binding for diagnostics. Once configured, add `[Install]` with
`WantedBy=multi-user.target`, reload systemd, and restart `caddy-public`.
From Forge, repeat the trusted HTTPS checks against the Home LAN address
and confirm private Host headers are still rejected. Do not bind the public
edge to every interface or repurpose the private Caddy listener on port 443.

For HTTP-to-HTTPS redirects, also publish
`PublishPort=<home-lan-ip>:18080:80/tcp`. The example sends an HTTP 308 only
for the listed public sites and returns 404 for other hosts. Test with an
explicit HTTP URL before forwarding. The libook site fragment includes its
own redirect.

## Wi-Fi access via the public hostname

If cellular works but Wi-Fi times out before TLS, test the WAN IP and the
Home listener separately using `curl --resolve` and `curl --connect-to`,
respectively. In the observed failure, the gateway forwarded Wi-Fi SYNs to
Home's Servers interface with their original source, while Home's return
route to Wi-Fi used its other interface. A targeted UniFi Masquerade rule
fixed HTTPS for a test client. Use the Servers network as the egress, the
intended Wi-Fi clients as the IPv4 source, and only Home TCP 18443 as the
destination. Leave the translated port unset. Test normal HTTPS and a real
libook device sync before retiring the tunnel. If plain HTTP also needs
loopback, use a separate equivalent rule for Home TCP 18080.

## WAN handoff and rollback

- Verify the existing UniFi TCP 443 rule and the new Home listener address,
  host firewall, and WAN IPv4/IPv6 rules. Map WAN TCP 443 to Home's port 18443 and WAN
  TCP 80 to Home's port 18080. Do not forward to the existing Caddy wildcard. Leave Knot's separate
  Git SSH rule untouched. Keep Forge Caddy running with TLS for both upstreams;
  verify certificate renewal on Forge after it no longer receives WAN 443.
- Check Knot clone/push and a Spindle build with live logs from outside. If
  either breaks, restore the previous UniFi TCP 443 forward and revert the TCP 80 rule.
- Move the tunnel hostnames one at a time in the existing DNS zones. Use a
  DNS-only WAN origin record for the PDS to bypass Cloudflare's HTTP proxy
  timeout. Recheck OAuth, a full external CAR download, the Spotify callback,
  Indigo sign-in, and libook device sync before retiring the connector. If a
  route fails, restore its original proxied tunnel record.
- Only at retirement, remove `cloudflared/config.yml` from required Home
  backups and verify a fresh backup. Do not remove the connector or its
  credentials before the rollback window closes.
