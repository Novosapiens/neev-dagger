#!/usr/bin/env bash
# Installs pinned, checksum-verified tools into /usr/local/bin for CI (Linux amd64).
# Usage: .github/install.sh dagger woodpecker-cli
# Versions come from DAGGER_VERSION and WOODPECKER_VERSION.
set -euo pipefail
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

fetch() { # fetch URL_DIR FILE CHECKSUMS_FILE
  curl -fsSLO "$1/$2"
  curl -fsSL "$1/$3" -o checksums.txt
  grep " $2\$" checksums.txt | sha256sum -c -
}

for tool in "$@"; do
  case "$tool" in
    dagger)
      file="dagger_v${DAGGER_VERSION:?}_linux_amd64.tar.gz"
      fetch "https://dl.dagger.io/dagger/releases/${DAGGER_VERSION}" "$file" checksums.txt
      tar xzf "$file" dagger
      sudo install dagger /usr/local/bin/dagger
      dagger version
      ;;
    woodpecker-cli)
      file="woodpecker-cli_linux_amd64.tar.gz"
      fetch "https://github.com/woodpecker-ci/woodpecker/releases/download/v${WOODPECKER_VERSION:?}" "$file" checksums.txt
      tar xzf "$file" woodpecker-cli
      sudo install woodpecker-cli /usr/local/bin/woodpecker-cli
      woodpecker-cli --version
      ;;
    *) echo "unknown tool: $tool" >&2; exit 2 ;;
  esac
done
