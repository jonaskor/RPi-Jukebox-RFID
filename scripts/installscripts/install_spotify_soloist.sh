#!/usr/bin/env bash

set -euo pipefail

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
REPO_ROOT="$(cd "$(dirname "$SCRIPT_PATH")/../.." && pwd)"
INSTALLER_PATH="/usr/local/sbin/install_spotify_soloist.sh"
BIN_PATH="/usr/local/bin/soloist"
NEW_BIN_PATH="${BIN_PATH}.new.$$"
SYSTEMD_DIR="/etc/systemd/system"
TEMP_DIR=""

if [[ "$EUID" -ne 0 ]]; then
    printf 'Run this installer as root (for example: sudo %s).\n' "${BASH_SOURCE[0]}" >&2
    exit 1
fi

case "$(uname -m)" in
    armv7l|armv6l|armhf)
        SOLOIST_ARCH="arm32"
        ;;
    aarch64|arm64)
        SOLOIST_ARCH="arm64"
        ;;
    *)
        case "$(dpkg --print-architecture 2>/dev/null || true)" in
            armhf)
                SOLOIST_ARCH="arm32"
                ;;
            arm64)
                SOLOIST_ARCH="arm64"
                ;;
            *)
                printf 'Unsupported Soloist architecture: %s\n' "$(uname -m)" >&2
                exit 2
                ;;
        esac
        ;;
esac

if [[ ! -f /etc/default/spotify-soloist ]]; then
    install -o root -g root -m 600 /dev/null /etc/default/spotify-soloist
    printf '# Add your Spotify Soloist API key below.\nSPOTIFY_API_KEY=\n' > /etc/default/spotify-soloist
    chmod 600 /etc/default/spotify-soloist
fi

TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"; rm -f "$NEW_BIN_PATH"' EXIT

DOWNLOAD_URL="https://soloist-builds.spotifycdn.com/soloist_release_${SOLOIST_ARCH}.tar.gz"
printf 'Downloading official Spotify Soloist (%s)...\n' "$SOLOIST_ARCH"
curl --fail --location --proto '=https' --tlsv1.2 --silent --show-error \
    --max-time 300 --output "$TEMP_DIR/soloist.tar.gz" "$DOWNLOAD_URL"
tar -xzf "$TEMP_DIR/soloist.tar.gz" -C "$TEMP_DIR"
CANDIDATE="$(find "$TEMP_DIR" -type f -name soloist -print -quit)"
if [[ -z "$CANDIDATE" ]]; then
    printf 'Spotify Soloist archive did not contain a soloist binary.\n' >&2
    exit 3
fi
chmod 755 "$CANDIDATE"
if ! "$CANDIDATE" --version; then
    printf 'Downloaded Spotify Soloist binary failed its version check.\n' >&2
    exit 4
fi
install -o root -g root -m 755 "$CANDIDATE" "$TEMP_DIR/soloist.new"
install -d -o root -g root -m 755 "$(dirname "$BIN_PATH")"
install -o root -g root -m 755 "$TEMP_DIR/soloist.new" "$NEW_BIN_PATH"
mv -f "$NEW_BIN_PATH" "$BIN_PATH"

if [[ -f "$REPO_ROOT/misc/spotify-soloist.service" ]]; then
    install -o root -g root -m 644 "$REPO_ROOT/misc/spotify-soloist.service" \
        "$SYSTEMD_DIR/spotify-soloist.service"
    install -o root -g root -m 644 "$REPO_ROOT/misc/spotify-soloist-update.service" \
        "$SYSTEMD_DIR/spotify-soloist-update.service"
    install -o root -g root -m 644 "$REPO_ROOT/misc/spotify-soloist-update.timer" \
        "$SYSTEMD_DIR/spotify-soloist-update.timer"
fi

if [[ "$SCRIPT_PATH" != "$INSTALLER_PATH" ]]; then
    install -o root -g root -m 755 "$SCRIPT_PATH" "$INSTALLER_PATH"
fi

systemctl daemon-reload
systemctl enable spotify-soloist.service
systemctl enable --now spotify-soloist-update.timer

if systemctl is-active --quiet spotify-soloist.service; then
    systemctl try-restart spotify-soloist.service
fi

printf 'Installed %s. Configure /etc/default/spotify-soloist, then start spotify-soloist.service.\n' "$BIN_PATH"
