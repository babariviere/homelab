---
name: debug-fleet
description: Diagnose homelab bootc deployment, image publishing and signing, Quadlet startup, and reciprocal restic backups.
---

# Debug the fleet

Select the role from the [README](../../../README.md) and its SSH target from the operator inventory. Confirm `hostname` over SSH with `BatchMode=yes` and `StrictHostKeyChecking=yes`. Start read-only. Report the failed layer before proposing a restart, switch, promotion, or prune.

## “Did the update work?”

1. Separate build, registry publish, and signature verification. PR builds can pass while a main-branch publish fails. Check the failed Actions **step**. GHCR anonymous pull visibility and the repo's Actions package-write permission are independent.
2. Compare the expected **digest** with `bootc status --json`: `.spec.image.image` is the tracked ref; `.status.staged.image.imageDigest` is next boot; `.status.booted.image.imageDigest` is running. Keep `.status.rollback.image.imageDigest` in the incident notes. A tag or successful staging job does not prove a boot.
3. For VM-test failures, check the last successful assertion in the job log. If the digest passed, rerun the individual file or unit checks inside the existing VM before rebuilding it. After a real boot, confirm SSH, the booted digest, required services, and an application response. Distinguish an absent unit from removed data.

## Unit differs from the repo

Before editing a rootful Quadlet, run [`scripts/quadlet-audit UNIT.service`](../../../scripts/quadlet-audit) on the host. Check the loaded source, the drop-ins and their image comparisons. An identical copy in `/etc` can still hide the next image update. Inspect differences privately. Also check systemd masks and service drop-ins. For spindle, distinguish the host VM unit from the service **inside** that VM.

For Piper reboot persistence, run [check-piper-boot](../../../scripts/check-piper-boot) on Home. It regenerates units from the booted image and persistent configuration without using runtime Quadlets. Report a pass as **configured for boot with this image**. Report **verified after reboot** only after observing the new boot and checking Piper through its proxy. A staged image is a separate deployment.

Use bounded logs (`journalctl -u UNIT -n 25 --no-pager`); extract only relevant, redacted lines. Never paste environment files, auth headers, restic passwords, or signing keys.

## “Are backups working?”

Check **both directions**. Each sender pushes to the other host:

1. On the sender: `systemctl list-timers fleet-backup.timer` and `systemctl show fleet-backup.service -p Result -p ExecMainStatus`. An inactive oneshot after success is normal. On the receiver check `fleet-receiver.service`.
2. On the sender, use the root-only environment as described in [peer backups](../../../docs/backups.md), with tracing off. Run `restic snapshots --no-lock --host "$FLEET_ROLE" --json`; select the newest snapshot by time, not array order. Report its ID and UTC time for this role. Compare age with the nightly schedule. A healthy timer alone does not prove delivery.
3. For recovery claims, name the item last restored and what was compared. Follow the runbook for isolated restores. Never restore over production. The local `tests/backup-roundtrip` fixture checks transport and append-only behavior, not live coverage or off-site storage.
