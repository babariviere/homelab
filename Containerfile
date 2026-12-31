ARG FLEET_ROLE=home
FROM scratch AS ctx
COPY hosts/home/build /

FROM scratch AS hearth-ctx
COPY hosts/hearth/build /

# Match the Debian 13 runtime and the full default feature set of the
# preloaded Tranquil runtime image. The local patches do not change the schema.
FROM docker.io/library/rust:1.101.0-slim-trixie@sha256:a0a889b16d00a64526373e9066a2b276b9ed8d4ca2c9e0c9607dbfeaab4db411 AS tranquil-src
WORKDIR /src
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates git patch pkg-config libssl-dev clang mold protobuf-compiler && \
    rm -rf /var/lib/apt/lists/*
ADD https://tangled.org/tranquil.farm/tranquil-pds/archive/fbfaf64198c9a5d404d99098091a2fac1778ad52.tar.gz /tmp/pds.tar.gz
RUN echo '26aff9f09f13220c256abf7d5985362eeca8ccdb98173f256b2fdad3efc27470  /tmp/pds.tar.gz' | sha256sum -c - && \
    tar -xzf /tmp/pds.tar.gz --strip-components=1

FROM tranquil-src AS tranquil-server
COPY hosts/home/build/tranquil-collection-counts.patch /tmp/counts.patch
COPY hosts/home/build/tranquil-security-lock.patch /tmp/security.patch
RUN patch -p1 < /tmp/counts.patch && patch --fuzz=0 -p1 < /tmp/security.patch
ENV SQLX_OFFLINE=true RUSTFLAGS="-C linker=clang -C link-arg=-fuse-ld=mold"
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/usr/local/cargo/git \
    --mount=type=cache,target=/src/target \
    cargo build --locked --release -p tranquil-server && \
    install -m 0755 target/release/tranquil-server /tmp/tranquil-pds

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
COPY --from=tranquil-server /tmp/tranquil-pds /usr/libexec/tranquil-pds/tranquil-pds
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
