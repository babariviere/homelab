ARG FLEET_ROLE=home
FROM scratch AS ctx
COPY hosts/home/build /

# The UI and the Tranquil v0.9.1 Quadlet pin must be updated together.
FROM docker.io/library/node:24-bookworm-slim@sha256:f3690d9da7fcdea20facb2f14f08cbd0f6e442164d8b4bae44f11e850597b48f AS tranquil-ui
WORKDIR /src
ARG UI_REV=afe2db0d2f78d2bec64c269ed5e4179f4854ea5c9435e84df350f9afe818c265
ADD https://tangled.org/babariviere.com/tranquil-frontend/archive/${UI_REV}.tar.gz /tmp/ui.tar.gz
RUN echo '593a68543772138218d830e0a922c6948243895943dde925480954b1b4fe126f  /tmp/ui.tar.gz' | sha256sum -c - && \
    tar -xzf /tmp/ui.tar.gz --strip-components=1 && \
    npm install --global pnpm@12.14.0 && pnpm install --frozen-lockfile && pnpm build && \
    test -s dist/homepage.html && test -s dist/.vite/manifest.json && test -s dist/oauth-client-metadata.json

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
COPY --from=tranquil-ui /src/dist/ /usr/share/tranquil-pds/frontend/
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
