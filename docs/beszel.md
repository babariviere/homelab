# Beszel host monitoring

Pilot on forge first. Leave home unchanged until forge reports sensible
metrics, reconnects after an agent restart, and delivers an alert to the
intended device. The monitoring VM is managed separately from this repo.

The fleet image runs the checksum-pinned native agent under systemd. The
initial Quadlet could send host metrics, but Fedora's SELinux policy blocked
its connections to the metrics sockets. The native agent uses outbound HTTPS
WebSockets over the tailnet and exposes no listener. Two local Unix-socket
proxies expose only the Podman stats and systemd queries needed for metrics.
The agent does not receive the raw Podman socket or host journal access.
Full container inspect and logs are intentionally unavailable.

See upstream's [systemd guide](https://beszel.dev/guide/systemd) and
[Podman guide](https://beszel.dev/guide/podman).

## Enroll one host

1. From the host, verify `curl -fsS "$HUB_URL/api/health"` with the actual
   tailnet HTTPS hub URL. Don't bypass certificate checks. In the dashboard,
   add a system for this host and copy its hub public key and per-system
   token. The host field is bookkeeping for this outbound-only setup;
   the hub does not dial the agent.
2. On the host, `sudo install -d -m 0700 /etc/beszel-agent`. Create the
   root-owned, mode-0600 `/etc/beszel-agent/agent.env` using `sudoedit`:

   ```dotenv
   HUB_URL=https://your-hub.example
   KEY=ssh-ed25519 paste-the-hub-public-key-here
   ```

3. Enter the token without putting it in shell history, using Bash:

   ```bash
   sudo -v
   read -rsp 'Beszel system token: ' beszel_token; printf '\n'
   printf '%s\n' "$beszel_token" | sudo install -m 0600 /dev/stdin /etc/beszel-agent/token
   unset beszel_token
   ```

4. With the signed image booted, enable the agent on the enrolled host.
   It is not enabled by default, so unenrolled hosts don't start the proxies.

   ```sh
   sudo systemctl enable --now beszel-agent.service
   sudo systemctl status beszel-agent.service --no-pager
   ```

   Confirm the dashboard shows CPU, memory, disk, Podman containers and
   systemd services. Compare disk usage with `df -h / /var`; don't enable a disk alert for a metric that
   does not reflect the filesystem you care about. Start with offline and
   sustained high-disk-use alerts. Test disconnect and recovery by stopping
   and restarting **only** `beszel-agent.service`, allowing for the alert
   threshold, and confirm receipt on the actual subscriber device.
5. For agent updates, wait for the fleet workflow to publish the signed
   image. Follow the [fleet trust and bootc runbook](forge.md) and verify
   the booted digest and the agent after reboot. Local enrollment persists.

To roll back, disable and stop the agent and stop its two proxy units.
Leave the monitoring data intact.
