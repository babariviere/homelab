# Trust on a fresh Home disk

The disk workflow resolves Home's `:latest`, verifies the signature on that
digest with the fleet public key, and passes the same digest to the builder.
A tag move cannot change the image supplied to the action. See the job
summary for the verified input. A successful build is not a boot test.

The ISO kickstart sets the installed origin to the enforced Home `:latest`.
QCOW2 may initially track the build digest or lack signature enforcement.
At first boot, compare the booted digest in `bootc status --json` with the
job summary. Stop on mismatch. Run `/usr/libexec/fleet-require-trust`.
If the guard fails, keep the update timer stopped; never disable the guard.
Follow the [fleet bootstrap and switch checks](../docs/forge.md), using
`bootc switch --enforce-container-sigpolicy ghcr.io/babariviere/home-os:latest`.
Check the staged digest against the intended promotion before reboot.
Only resume unattended updates after the booted digest and guard both pass.
