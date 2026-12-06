# Beszel host monitoring

Pilot on forge first. Leave home unchanged until forge reports sensible
metrics, reconnects after an agent restart, and delivers an alert to the
intended device. The monitoring VM is managed separately from this repo.

This Quadlet uses outbound HTTPS WebSockets over the tailnet. It opens no
agent listener and mounts neither the Podman API socket nor host journals.
It reports host metrics, not individual services or containers.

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

4. For a pilot before the Quadlet is baked into the image, install a
   temporary copy from the checkout. It disappears at reboot:

   ```sh
   sudo install -D -m 0644 \
     common/root/usr/share/containers/systemd/beszel-agent.container \
     /run/containers/systemd/beszel-agent.container
   sudo systemctl daemon-reload
   sudo systemctl start beszel-agent.service
   sudo systemctl status beszel-agent.service --no-pager
   ```

   Confirm the dashboard shows current CPU, memory, and disk readings. Compare
   disk usage with `df -h / /var`; don't enable a disk alert for a metric that
   does not reflect the filesystem you care about. Start with offline and
   sustained high-disk-use alerts. Test disconnect and recovery by stopping
   and restarting **only** `beszel-agent.service`, allowing for the alert
   threshold, and confirm receipt on the actual subscriber device.
5. Push the Quadlet change to the homelab repository and wait for the fleet
   workflow to publish the signed image. Apply the update with bootc and
   verify the booted digest and the agent after reboot. Its local config
   and root-only token file persist; the temporary Quadlet does not.

To roll back, stop the agent and move `agent.env` out of its configured path
so it doesn't start at the next boot. Leave the monitoring data intact.
