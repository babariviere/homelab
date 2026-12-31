ARG FLEET_ROLE=home
FROM scratch AS ctx
COPY hosts/home/build /

FROM scratch AS hearth-ctx
COPY hosts/hearth/build /

FROM ghcr.io/ublue-os/ucore:stable AS fleet
COPY common/root/usr /usr
COPY cosign.pub /usr/share/fleet/cosign.pub
RUN /usr/libexec/fleet-install-trust
RUN --mount=type=cache,dst=/var/cache --mount=type=tmpfs,dst=/tmp \
    --mount=type=tmpfs,dst=/var/log --mount=type=tmpfs,dst=/var/lib/dnf \
    dnf5 install -y restic htop tuned python3 xdg-dbus-proxy && \
    systemctl enable tailscaled.service tuned.service fleet-image-clean.timer bootc-fetch-apply-updates.timer

RUN set -eu; test "$(uname -m)" = x86_64; work="$(mktemp -d)"; \
    curl -fLsS --retry 3 -o "$work/agent.tar.gz" \
      https://github.com/henrygd/beszel/releases/download/v0.21.2/beszel-agent_linux_amd64.tar.gz; \
    printf '%s  %s\n' 0359a4c3b9d800ba865b2be4081c7f0df8ba29a8c5c0ac76e72f490f28496909 "$work/agent.tar.gz" | sha256sum -c; \
    tar -xzf "$work/agent.tar.gz" -C "$work" beszel-agent; \
    install -m 0755 "$work/beszel-agent" /usr/libexec/fleet/beszel-agent; \
    rm -rf "$work"

FROM fleet AS forge
COPY hosts/forge/quadlets /usr/share/containers/systemd
COPY hosts/forge/Caddyfile /etc/forge/Caddyfile
COPY hosts/forge/forge-build-clean /etc/forge/forge-build-clean
COPY hosts/forge/forge-build-clean.service hosts/forge/forge-build-clean.timer /usr/lib/systemd/system/
RUN systemctl enable forge-build-clean.timer

FROM fleet AS hearth
# Hearth host: fleet base plus the headless desktop/Chromium libraries needed
# by Hermes screen/browser tools. Hermes itself lives in the user home.
RUN --mount=type=bind,from=hearth-ctx,source=/,target=/ctx \
    --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/build.sh

FROM fleet AS home
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/build.sh
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=tmpfs,dst=/tmp bash /ctx/install-goat.sh
COPY hosts/home/quadlets /usr/share/containers/systemd
# bootc reuses an existing reference in the bound store. Never ship :latest.
ARG CADDY_DIGEST
RUN test "${#CADDY_DIGEST}" -eq 71 && \
    echo "$CADDY_DIGEST" | grep -Eq '^sha256:[0-9a-f]{64}$' && \
    unit=/usr/share/containers/systemd/caddy/caddy.container && \
    sed -i "s|^Image=ghcr.io/babariviere/caddy:latest$|Image=ghcr.io/babariviere/caddy@$CADDY_DIGEST|" "$unit" && \
    grep -Fx "Image=ghcr.io/babariviere/caddy@$CADDY_DIGEST" "$unit" && \
    mkdir -p /usr/lib/bootc/bound-images.d && \
    ln -sf /usr/share/containers/systemd/caddy/caddy.container \
      /usr/lib/bootc/bound-images.d/caddy.container

FROM ${FLEET_ROLE} AS final
RUN bootc container lint
