# Home ingress upgrade checks

The examples are not the active proxy configuration. Before upgrading,
compare the host-local Caddyfile and cloudflared config with the examples.
Route only the exact Piper hostname to piper:8080. Both proxies reach it on
piper-ingress.network. Keep the tunnel's final 404. Do not publish Piper
on the host.

Cloudflared now reaches libook via libook.network. Review the trusted proxy
in libook's host-local config. Trust only the tunnel proxy on this network,
not every private address. Check that Caddy can still reach Home Assistant
and that Home Assistant trusts only its intended proxy.

Use the Caddy names for Paperless and SilverBullet, not host ports 8000 and
3000. Existing local firewall overrides can differ from the image. Verify
SSH access through the Servers VLAN before removing access through the Thread
VLAN. Access Cockpit and the Syncthing GUI through an authenticated admin
path, not an open LAN firewall port.

The SilverBullet 3.0.1 image reads the same host state directory, now mounted
at /data. Review trusted custom plugs before upgrading: 3.0.1 loads plug
files only from Library/.

## Verify effective exposure

These are read-only operator checks. Image defaults do not prove which
ports a running host exposes. Keep deployment addresses and results private.

### On Home

```sh
sudo ss -lntup
sudo podman port -a
sudo firewall-cmd --state
sudo firewall-cmd --get-active-zones
for zone in public FedoraServer; do
    sudo firewall-cmd --zone="$zone" --list-all
    sudo firewall-cmd --permanent --zone="$zone" --list-all
done
```

Check both IPv4 and IPv6 wildcard listeners. Inspect both command outputs:
host-network services can appear in `ss` without a Podman mapping, and
Podman can forward a published port without a listening socket. Expect Caddy
on TCP 80/443 and UDP 443, and no
host publication for Piper, Paperless or SilverBullet. Investigate other bindings,
including host-network admin interfaces, against the site's intended access.

Confirm the Servers VLAN interface is in `public` and the Thread VLAN
interface is in `FedoraServer`. Compare runtime and permanent services,
ports, forward-ports, rich rules and source assignments. Both zones need
mDNS, DHCPv6 client traffic and TCP 21063-21080 for HomeKit. Only the
Servers zone should allow SSH and Syncthing sync. Neither zone should
allow direct backend or admin GUI access. Review any other active zones
and firewalld policies that match these clients.

### At the UniFi gateway and client networks

- In UniFi Network, inspect WAN port forwarding, active UPnP mappings,
  and WAN-to-internal firewall rules (IPv4 and IPv6). None should grant
  inbound access to Home. An outbound Cloudflare tunnel needs no forward.
- Review inter-VLAN rules in evaluation order for each source VLAN and
  both Home addresses. Check routed access from an actual client: from
  an untrusted VLAN, direct TCP connections to ports 3000, 8000, 8123,
  8384 and 9090 must not succeed. For example, run
  `nc -vz -w 3 "$HOME_SERVER_IP" 8000` with the site's Servers VLAN address.
  Repeat for applicable IPv6 addresses. On an allowed VLAN, verify the
  intended Caddy URL works over HTTPS. Same-VLAN traffic need not pass
  through the gateway; check host controls from that segment too.
- From an external client with Wi-Fi and Tailscale off, confirm direct
  connections cannot reach Home. Use the actual WAN address for IPv4
  and Home's global address if IPv6 is routed. Do not use a proxied DNS
  name for this test: it would test Cloudflare instead of direct access.

### At Cloudflare

Check DNS and the tunnel's public hostnames against the exact names in
the active tunnel configuration. Confirm the Piper hostname matches its OAuth URLs, there is no
wildcard route, and that unmatched tunnel requests end at the 404 rule.

In Zero Trust, open Access applications. For each hostname meant to be
private, check hostname and path coverage, allowed identities and policy
order, including any Bypass or service-token policies. A tunnel alone is
not an identity check. From outside the LAN, request a protected URL
without cookies or tokens (for example, `curl -sS -D - -o /dev/null
"$PROTECTED_URL"`). Expect an Access sign-in redirect or denial, not an
origin response. Confirm an allowed identity can sign in and a disallowed
identity cannot. For intentionally public protocol endpoints such as the
PDS, verify the expected public response instead of requiring interactive
Access login.

See [Public ingress cutover](../../docs/public-ingress.md) for staging a separate
listener while Cloudflare Tunnel remains active.
