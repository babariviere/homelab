# Reciprocal off-site backup over Tailscale

| Sender | Destination | What crosses the link |
|---|---|---|
| Home | Hezflix, private repo `home/` | Completed Home snapshots read from Forge's LAN receiver |
| Forge | Hezflix, private repo `forge/` | Completed Forge snapshots read from Home's LAN receiver |
| Hezflix | **Home**, private repo `hezflix/` | Selected application state and settings, no media |

Keep the existing LAN jobs. Do not copy incoming repository directories as
files, expose a LAN receiver to the tailnet, or give a friend a repository
encryption password. No off-site sender timer is enabled by the image.
Provision the receivers first: [Home receiver](offsite-receiver.md), and
the corresponding receiver runbook in the Hezflix OS repository. The Hezflix
application sender is configured in that repository too.

## Send an existing role's snapshots (repeat on Home and Forge)

1. Install the image containing `fleet-offsite-copy.service`. Check the
   latest LAN snapshot for this role. Size the initial copy and retention
   **before** starting: the first run copies all available snapshots matching
   that host and the `fleet` tag. Subsequent runs skip snapshots already
   copied, including after a missed night. Coordinate pruning, or old
   snapshots still present on the LAN can be copied back.
2. As root, with tracing off, create `/etc/fleet-offsite` mode 0700. Give
   its files mode 0600. Create two single-line repository URL files using a
   private editor. Do not put their contents in shell history or the repo.
   The examples below are **formats**, not working credentials:

   - `lan.url`: `rest:https://ROLE:LAN_TRANSPORT_PASSWORD@LAN_RECEIVER:8585/ROLE/`
   - `offsite.url`: `rest:https://ROLE:OFFSITE_TRANSPORT_PASSWORD@HEZFLIX_TAIL_ADDRESS:8586/ROLE/`

   Substitute this sender's role for both occurrences of ROLE. URL-encode
   reserved characters in credentials. Each receiver uses a different REST
   password. Combine the two verified public TLS certificates (or issuing
   CAs) in `receivers.pem`; each URL must match its certificate's SAN.
3. Generate an independent random off-site **encryption** password in
   `offsite.pass`. Keep a recovery copy and connection details outside both
   sites. The source password file is the one your LAN sender already uses.
   Set `copy.env` as follows, replacing the role and source password path:

   ```ini
   FLEET_ROLE=home
   RESTIC_FROM_REPOSITORY_FILE=/etc/fleet-offsite/lan.url
   RESTIC_FROM_PASSWORD_FILE=/absolute/path/to/existing/lan-repository-password
   RESTIC_REPOSITORY_FILE=/etc/fleet-offsite/offsite.url
   RESTIC_PASSWORD_FILE=/etc/fleet-offsite/offsite.pass
   RESTIC_CACERT=/etc/fleet-offsite/receivers.pem
   ```

4. In a clean root shell, load **only** this environment:
   `set -a; source /etc/fleet-offsite/copy.env; set +a`.
   Only for a **new, empty** destination run
   `restic init --copy-chunker-params`. For an existing destination, inspect
   `restic snapshots` instead. Never initialize over a missing mount.
5. Start `fleet-offsite-copy.service` once. Check its exit status and
   `restic snapshots --host "$FLEET_ROLE" --tag fleet` on the destination.
   After an isolated restore drill, enable `fleet-offsite-copy.timer`
   with `systemctl enable --now fleet-offsite-copy.timer`. It runs after
   the usual LAN backup window, independently of the LAN timer.

Monitor the newest destination snapshot for **each** sender. Alert outside
the sender if it is more than 36 hours old, a service fails, or a quota
approaches its limit. A powered-off sender cannot report its own failure.

**Restore drills are offline only.** Fetch a named snapshot to new, private
scratch storage, disconnect the test environment from the network and inspect
a document or open the copied database there. Never restore into live paths,
attach production volumes, or start a second connected service with the same
identity. The fixture `tests/offsite-copy` uses only disposable repositories.
