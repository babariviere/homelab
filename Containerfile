ARG FLEET_ROLE=home
FROM scratch AS ctx
COPY hosts/home/build /

FROM ghcr.io/ublue-os/ucore:stable AS fleet
COPY common/root/usr /usr
RUN --mount=type=cache,dst=/var/cache --mount=type=tmpfs,dst=/tmp \
    --mount=type=tmpfs,dst=/var/log --mount=type=tmpfs,dst=/var/lib/dnf \
    dnf5 install -y restic htop tuned && \
    systemctl enable tailscaled.service tuned.service fleet-image-clean.timer

FROM fleet AS forge
COPY hosts/forge/quadlets /usr/share/containers/systemd
COPY hosts/forge/Caddyfile /etc/forge/Caddyfile
COPY hosts/forge/forge-build-clean /etc/forge/forge-build-clean
COPY hosts/forge/forge-build-clean.service hosts/forge/forge-build-clean.timer /usr/lib/systemd/system/
RUN systemctl enable forge-build-clean.timer
# Updates are staged by the operator. Do not inherit home's reboot policy.
RUN systemctl disable bootc-fetch-apply-updates.timer

FROM fleet AS home
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/build.sh
RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=tmpfs,dst=/tmp bash /ctx/install-goat.sh
COPY hosts/home/quadlets /usr/share/containers/systemd
RUN mkdir -p /usr/lib/bootc/bound-images.d && \
    ln -sf /usr/share/containers/systemd/caddy/caddy.container \
      /usr/lib/bootc/bound-images.d/caddy.container

FROM ${FLEET_ROLE} AS final
RUN bootc container lint
