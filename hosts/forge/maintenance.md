### Knot release review

The Quadlet pins the index for the [v1.21.0 release](https://atcr.io/r/tangled.org/knot?tag=v1.21.0). This release adds private repositories.
Preload the exact `Image=` reference, not the older `:2` tag.
`check-updates` compares the running pinned reference with the index for
`:latest`. A difference calls for review, not an automatic pull or restart.
ATCR may require credentials. Do not compare the image ID or the amd64
child manifest with the index digest.

[GHSA-35g8-35p8-c8fw](https://github.com/advisories/GHSA-35g8-35p8-c8fw)
affects russh through 0.63.1. The first fixed version is 0.63.2.
Upstream Knot v1.20.2 locks russh 0.66.1. Verify the published image
against that source before rollout; the index alone does not establish a fix.
The older local fallback applies `knot/russh-0.63.patch` to v1.20.1
before its locked build. The patch locks russh 0.63.3 and
adapts Knot to its channel-open API. Build from this directory:

    podman build --pull=always --no-cache -f knot/Containerfile -t localhost/knot:candidate knot/

To check the patched source, run `cargo tree --locked -p knot-server -i
russh` and `cargo test --locked -p knot-ssh`. Record the built image ID
and use only a reviewed immutable digest for rollout. A local build does
not replace the Quadlet pin. Before switching back to a published image,
an operator must obtain a fixed upstream build, verify its source and
resolved russh version, then review the new release index digest.

### Spindle maintenance

The VM root is a sparse 64 GiB qcow2; after growing the image with
`qemu-img resize`, the guest's `resize-spindle-root` unit grows the ext4
root online before spindle starts. From NixOS 26.11 the QEMU launcher uses
virtiofsd, so the container drop-in must keep the virtiofsd capabilities
and add `/dev/fuse` (`hosts/forge/quadlets/spindle-vm.container.d/20-virtiofs-cap.conf`).
Do not grow the old 24 GiB root without checking free space inside the guest.

In `hosts/forge/spindle`, run `nix flake update nixpkgs` for the NixOS
26.11 coordinator guest. Keep `system.stateVersion` at 26.05 for the
existing disk. Tangled's workflow microVM uses its own 26.05 input:
its initrd module is incompatible with 26.11. Refresh that input with
`nix flake update tangled/nixpkgs`. Evaluate before scheduling a build:

    nix eval --raw --no-write-lock-file .#nixosConfigurations.spindle.config.system.build.vm.drvPath

On a dedicated x86_64-linux scratch builder, inventory and scan the actual
VM closure (not the Nix launcher image). Run inside the same Nix store as
the build, with `vulnix` available:

    nix build --no-write-lock-file --out-link vm-review .#nixosConfigurations.spindle.config.system.build.vm
    nix flake metadata --json --no-write-lock-file . > guest-inputs.json
    nix path-info --recursive --json ./vm-review > guest-closure.json
    vulnix --json "$(readlink -f vm-review)" > guest-findings.json

Keep the lock, reports, UTC scan date, tool versions and vulnerability
database date with the build record. Review matches and scanner gaps,
including vendored Rust crates and packages inside generated disk images.
An evaluated derivation or dry run alone is not a closure inventory.

Test firewall installation and replacement without touching host rules
(run from this directory on a Linux system with user namespaces):

    unshare -Urn sh -ec 'nft -f spindle/spindle-isolation.nft; nft -f spindle/spindle-isolation.nft; nft list table inet fleet_spindle'

Keep the bridge name in the rules and network definition in sync. The
host-local published port is for Caddy. Do not route new connections from
other interfaces into the bridge. During an approved rollout, check that
the guest can reach its public dependencies and that Caddy still reaches
the health endpoint. Check that the guest cannot initiate connections to
Forge, the LAN or the tailnet.

Without a site allowlist the guest has no forwarded Internet access.
Before rollout, install a root-owned file under
`/etc/forge/spindle-egress.d/*.nft` with reviewed IPv4 and port pairs:

    add element inet fleet_spindle egress_udp { 1.1.1.1 . 53 }
    add element inet fleet_spindle egress_tcp { 1.1.1.1 . 53 }

These lines permit only the launcher's DNS resolver. Add required HTTPS
and other dependency endpoints individually. Do not allow the site's WAN
IP, a public address routed back into the LAN, or an unrestricted proxy.
If dependency addresses change, review replacements before reload. Leave
unreviewed destinations blocked. Test a public hairpin address as well
as an allowed endpoint during the approved rollout.
