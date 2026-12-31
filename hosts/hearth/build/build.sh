#!/bin/bash
# OS-level dependencies for Hermes on the hearth host.
# Hermes itself and its PM-managed tools live in the user's home directory;
# these are the system libraries and the headless desktop stack it needs.
set -ouex pipefail

# Clang + lld for Blood native builds.
dnf5 install -y --setopt=install_weak_deps=False \
  git curl tar unzip xz \
  clang lld \
  nodejs npm \
  libatomic \
  alsa-lib at-spi2-atk at-spi2-core atk cairo cups-libs dbus-libs expat \
  libX11 libXcomposite libXcursor libXdamage libXext libXfixes libXi \
  libXrandr libXtst libdrm fontconfig libuuid libxkbcommon libxshmfence \
  mesa-libgbm nss pango \
  tigervnc-x11-server xfce4-panel xfwm4 xfdesktop xfce4-settings \
  xfce4-terminal dbus-daemon xsetroot xset xdpyinfo xprop xorg-x11-xauth \
  setxkbmap dejavu-sans-fonts
