#!/usr/bin/env bash

SPOTIFY_SOLOIST_ACTIVE_FILE="${SPOTIFY_SOLOIST_ACTIVE_FILE:-/tmp/phoniebox_soloist_active}"
SPOTIFY_SOLOIST_BIN="${SPOTIFY_SOLOIST_BIN:-/usr/local/bin/soloist}"
SPOTIFY_SOLOIST_DATA_DIR="${SPOTIFY_SOLOIST_DATA_DIR:-}"

spotify_log() {
    printf '%s %s\n' "$(date '+%Y-%m-%d.%H:%M:%S')" "$*" >> "${PATHDATA}/../logs/debug.log"
}

spotify_is_uri() {
    case "${1:-}" in
        spotify:*|https://open.spotify.com/*)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

spotify_clear_active_flag() {
    if [[ "$EUID" -eq 0 ]]; then
        rm -f "$SPOTIFY_SOLOIST_ACTIVE_FILE"
    else
        sudo rm -f "$SPOTIFY_SOLOIST_ACTIVE_FILE"
    fi
}

spotify_soloist_data_dir() {
    if [[ -n "$SPOTIFY_SOLOIST_DATA_DIR" ]]; then
        printf '%s\n' "$SPOTIFY_SOLOIST_DATA_DIR"
    elif [[ -d /var/lib/soloist ]]; then
        printf '%s\n' /var/lib/soloist
    else
        printf '%s\n' /home/pi/.local/share/soloist
    fi
}

spotify_ctl() {
    if [[ ! -x "$SPOTIFY_SOLOIST_BIN" ]]; then
        printf 'Spotify Soloist binary is not executable: %s\n' "$SPOTIFY_SOLOIST_BIN" >&2
        return 127
    fi

    local data_dir
    data_dir="$(spotify_soloist_data_dir)"
    if [[ "$EUID" -eq 0 ]] && id pi >/dev/null 2>&1; then
        runuser -u pi -- env HOME=/home/pi "$SPOTIFY_SOLOIST_BIN" ctl "$@" --data-dir "$data_dir"
    else
        "$SPOTIFY_SOLOIST_BIN" ctl "$@" --data-dir "$data_dir"
    fi
}

spotify_is_active() {
    [[ -e "$SPOTIFY_SOLOIST_ACTIVE_FILE" ]] && return 0

    local now_json status mpd_status
    now_json="$(spotify_ctl now --json 2>/dev/null)" || return 1
    status="$(python3 -c '
import json
import sys

try:
    now = json.load(sys.stdin)
except (json.JSONDecodeError, TypeError):
    sys.exit(1)

item = now.get("item")
has_item = bool(item) and (
    isinstance(item, str)
    or (isinstance(item, dict) and bool(item.get("uri") or item.get("id")))
)
if now.get("is_active") is False or not has_item:
    sys.exit(1)

status = now.get("status")
if status in ("playing", "paused"):
    print(status)
else:
    sys.exit(1)
' <<< "$now_json")" || return 1

    if [[ "$status" == "paused" ]]; then
        mpd_status="$(mpc status 2>/dev/null)" || mpd_status=""
        [[ "$mpd_status" == *"[playing]"* ]] && return 1
    fi
    return 0
}

spotify_normalize_uri() {
    local uri="${1:-}"
    local path type id

    case "$uri" in
        https://open.spotify.com/*)
            path="${uri#https://open.spotify.com/}"
            path="${path%%\?*}"
            path="${path%%\#*}"
            path="${path%/}"
            if [[ "$path" == intl-*/* ]]; then
                path="${path#*/}"
            fi
            type="${path%%/*}"
            id="${path#*/}"
            ;;
        spotify:*)
            path="${uri#spotify:}"
            path="${path%%\?*}"
            path="${path%%\#*}"
            path="${path//\//:}"
            type="${path%%:*}"
            id="${path#*:}"
            ;;
        *)
            return 1
            ;;
    esac

    case "$type" in
        track|album|playlist|episode|show|artist) ;;
        *) return 1 ;;
    esac
    [[ -n "$id" && "$id" != "$path" && "$id" != */* && "$id" != *:* ]] || return 1
    printf 'spotify:%s:%s\n' "$type" "$id"
}

spotify_play_uri() {
    local uri

    if ! uri=$(spotify_normalize_uri "${1:-}"); then
        spotify_log "Rejected invalid Spotify URI: ${1:-}"
        printf 'Invalid Spotify URI: %s\n' "${1:-}" >&2
        return 2
    fi

    spotify_log "Stopping MPD before Soloist playback: ${uri}"
    mpc stop >/dev/null 2>&1 || true

    spotify_log "Activating Soloist Connect device"
    if ! spotify_ctl activate; then
        spotify_log "Soloist activation failed for ${uri}"
        return 1
    fi
    spotify_log "Starting Soloist playback: ${uri}"
    if ! spotify_ctl play "$uri"; then
        spotify_log "Soloist playback failed for ${uri}"
        return 1
    fi
    if ! touch "$SPOTIFY_SOLOIST_ACTIVE_FILE"; then
        spotify_log "Could not set Soloist active flag"
        return 1
    fi
    return 0
}

spotify_pause_for_mpd() {
    if spotify_is_active; then
        spotify_log "Pausing Soloist before local MPD playback"
        spotify_ctl pause >/dev/null 2>&1 || true
        spotify_clear_active_flag
    fi
}
