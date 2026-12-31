# Hermes host

`hermes` is the role for Bastien's always-on Hermes assistant host. The OS
image is `ghcr.io/babariviere/hermes-os`, built from the shared `fleet` stage
and signed/promoted by the same CI pipeline as `home-os` and `forge-os`.

The image is deliberately a clean fleet base:

- signed bootc trust and unattended updates;
- Tailscale, tuned, Podman, restic and the common fleet helpers;
- no public ingress and no application Quadlets.

Hermes itself is installed under its user's home directory (for example
`/home/hermes/.hermes`) rather than baked into `/usr`. Its code, skills,
sessions, memory and provider credentials therefore update independently of
the OS image and survive a bootc upgrade. Host-specific state and credentials
never belong in this repository.

## Build and publish

`just build-hermes` builds `localhost/hermes-os:candidate` locally. Main CI
builds and promotes `hermes-os:latest` through the same signing gate as the
other fleet images; `scripts/promote-fleet-image` accepts only the allowlisted
image repositories.

## First boot

Install the signed image, set the host's role environment to `FLEET_ROLE=hermes`,
then follow the trust/bootstrap steps in [forge.md](forge.md). The image
already ships the trust policy and `fleet-require-trust` guard; keep the
unattended update timer stopped until the booted digest and policy are checked.
The Hermes migration will populate the user home and its service separately.
