#!/usr/bin/bash
# Install the Bluesky AT Protocol CLI in the Home image.
set -euo pipefail

version=0.2.10
case "$(uname -m)" in
    x86_64) arch=x86_64; sha=ad8f77d8a6df21ded5798adfcf41f34ce3b472cbafb1fe3f2e3fc5a3377218ac ;;
    aarch64) arch=arm64; sha=8129fd598627a154b1a06e19e6398042f076b8739aa0ca3bc3f687cd80f202ba ;;
    *) echo "Unsupported goat architecture: $(uname -m)" >&2; exit 1 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
curl --proto '=https' --proto-redir '=https' --retry 3 -fsSL \
    "https://github.com/bluesky-social/goat/releases/download/v$version/goat_Linux_$arch.tar.gz" -o release.tar.gz
printf '%s  release.tar.gz\n' "$sha" | sha256sum -c -
tar -xzf release.tar.gz goat LICENSE-APACHE LICENSE-DUAL LICENSE-MIT
install -m 0755 goat /usr/bin/goat
install -d /usr/share/licenses/goat
install -m 0644 LICENSE-* /usr/share/licenses/goat/
/usr/bin/goat --version
