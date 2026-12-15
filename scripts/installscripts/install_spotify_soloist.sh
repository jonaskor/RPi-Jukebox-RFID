#!/usr/bin/env bash

set -euo pipefail

SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
REPO_ROOT="$(cd "$(dirname "$SCRIPT_PATH")/../.." && pwd)"
INSTALLER_PATH="/usr/local/sbin/install_spotify_soloist.sh"
BIN_PATH="/usr/local/bin/soloist"
NEW_BIN_PATH="${BIN_PATH}.new.$$"
SYSTEMD_DIR="/etc/systemd/system"
UNIT_DATA_DIR="/usr/local/share/spotify-soloist"
SOLOIST_DATA_DIR="/var/lib/soloist"
DOCKER_TEST="${DOCKER_RUNNING:-false}"
TEMP_DIR=""

if [[ "$EUID" -ne 0 ]]; then
    printf 'Run this installer as root (for example: sudo %s).\n' "${BASH_SOURCE[0]}" >&2
    exit 1
fi

if [[ "$DOCKER_TEST" == "true" ]]; then
    SOLOIST_ARCH="test"
else
    case "$(dpkg --print-architecture 2>/dev/null || true)" in
        armhf)
            SOLOIST_ARCH="arm32"
            ;;
        arm64)
            SOLOIST_ARCH="arm64"
            ;;
        *)
            case "$(uname -m)" in
                armv6l|armv7l)
                    SOLOIST_ARCH="arm32"
                    ;;
                aarch64)
                    SOLOIST_ARCH="arm64"
                    ;;
                *)
                    printf 'Unsupported Soloist architecture: %s\n' "$(uname -m)" >&2
                    exit 2
                    ;;
            esac
            ;;
    esac
fi

UNIT_SOURCE_DIR="$REPO_ROOT/misc"
if [[ ! -f "$UNIT_SOURCE_DIR/spotify-soloist.service" ]]; then
    UNIT_SOURCE_DIR="$UNIT_DATA_DIR"
fi

for required_file in \
    "$UNIT_SOURCE_DIR/spotify-soloist.service" \
    "$UNIT_SOURCE_DIR/spotify-soloist-update.service" \
    "$UNIT_SOURCE_DIR/spotify-soloist-update.timer"; do
    if [[ ! -f "$required_file" ]]; then
        printf 'Required Spotify Soloist unit file is missing: %s\n' "$required_file" >&2
        exit 5
    fi
done

if ! id pi >/dev/null 2>&1; then
    printf 'The Spotify Soloist service requires the pi user.\n' >&2
    exit 6
fi
PI_UID="$(id -u pi)"
PI_HOME="$(getent passwd pi | cut -d: -f6)"

if [[ ! -f /etc/default/spotify-soloist ]]; then
    install -o root -g root -m 600 /dev/null /etc/default/spotify-soloist
    printf '# Add your Spotify Soloist API key below.\nSPOTIFY_API_KEY=\n' > /etc/default/spotify-soloist
    chmod 600 /etc/default/spotify-soloist
fi
chown root:root /etc/default/spotify-soloist
chmod 600 /etc/default/spotify-soloist

SPOTIFY_API_KEY="$(sed -n 's/^SPOTIFY_API_KEY=//p' /etc/default/spotify-soloist | tail -n 1)"
if [[ -z "$SPOTIFY_API_KEY" ]]; then
    printf 'Set SPOTIFY_API_KEY in /etc/default/spotify-soloist before installing Soloist.\n' >&2
    exit 7
fi

TEMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TEMP_DIR"; rm -f "$NEW_BIN_PATH"' EXIT

if [[ "$DOCKER_TEST" != "true" ]]; then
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
else
    printf 'Docker test mode: skipping the device-specific Soloist binary download.\n'
fi

if [[ "$DOCKER_TEST" != "true" ]]; then
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y pipewire wireplumber
    if getent group audio >/dev/null; then
        usermod -aG audio pi
    fi
    loginctl enable-linger pi
    systemctl start "user@${PI_UID}.service"
    runuser -u pi -- env \
        HOME="$PI_HOME" \
        XDG_RUNTIME_DIR="/run/user/${PI_UID}" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${PI_UID}/bus" \
        systemctl --user enable --now pipewire.socket wireplumber.service
fi

install -d -o root -g root -m 755 "$UNIT_DATA_DIR"
if [[ "$UNIT_SOURCE_DIR" != "$UNIT_DATA_DIR" ]]; then
    install -o root -g root -m 644 "$UNIT_SOURCE_DIR/spotify-soloist.service" \
        "$UNIT_DATA_DIR/spotify-soloist.service"
    install -o root -g root -m 644 "$UNIT_SOURCE_DIR/spotify-soloist-update.service" \
        "$UNIT_DATA_DIR/spotify-soloist-update.service"
    install -o root -g root -m 644 "$UNIT_SOURCE_DIR/spotify-soloist-update.timer" \
        "$UNIT_DATA_DIR/spotify-soloist-update.timer"
fi
install -o root -g root -m 644 "$UNIT_DATA_DIR/spotify-soloist.service" \
    "$SYSTEMD_DIR/spotify-soloist.service"
install -o root -g root -m 644 "$UNIT_DATA_DIR/spotify-soloist-update.service" \
    "$SYSTEMD_DIR/spotify-soloist-update.service"
install -o root -g root -m 644 "$UNIT_DATA_DIR/spotify-soloist-update.timer" \
    "$SYSTEMD_DIR/spotify-soloist-update.timer"

install -d -o pi -g pi -m 700 "$SOLOIST_DATA_DIR"
if [[ "$DOCKER_TEST" != "true" ]]; then
    if systemctl is-active --quiet spotify-soloist.service; then
        systemctl stop spotify-soloist.service
    fi
    printf '%s\n' "$SPOTIFY_API_KEY" |
        runuser -u pi -- "$BIN_PATH" setup-api-key --data-dir "$SOLOIST_DATA_DIR"
fi

install -d -o root -g root -m 755 "$SYSTEMD_DIR/spotify-soloist.service.d"
printf '[Unit]\nWants=user@%s.service\nAfter=user@%s.service\n\n[Service]\nEnvironment=XDG_RUNTIME_DIR=/run/user/%s\n' \
    "$PI_UID" "$PI_UID" "$PI_UID" > "$TEMP_DIR/pipewire.conf"
install -o root -g root -m 644 "$TEMP_DIR/pipewire.conf" \
    "$SYSTEMD_DIR/spotify-soloist.service.d/pipewire.conf"

if [[ "$SCRIPT_PATH" != "$INSTALLER_PATH" ]]; then
    install -o root -g root -m 755 "$SCRIPT_PATH" "$INSTALLER_PATH"
fi

if [[ "$DOCKER_TEST" == "true" ]]; then
    printf 'Docker test mode: installed Soloist files without enabling system services.\n'
else
    systemctl daemon-reload
    systemctl enable spotify-soloist.service
    systemctl restart spotify-soloist.service
    systemctl enable --now spotify-soloist-update.timer
    printf 'Installed %s and started spotify-soloist.service.\n' "$BIN_PATH"
fi
