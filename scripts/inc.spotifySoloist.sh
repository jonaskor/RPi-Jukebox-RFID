#!/usr/bin/env bash

SPOTIFY_BACKEND_SETTING="${PATHDATA}/../settings/Spotify_Backend"
if [[ ! -f "$SPOTIFY_BACKEND_SETTING" && -f "${PATHDATA}/../settings/Spotify_Backend.sample" ]]; then
    cp "${PATHDATA}/../settings/Spotify_Backend.sample" "$SPOTIFY_BACKEND_SETTING"
    chmod 777 "$SPOTIFY_BACKEND_SETTING"
fi

if [[ -n "${SPOTIFY_BACKEND_ENV:-}" ]]; then
    SPOTIFY_BACKEND="$SPOTIFY_BACKEND_ENV"
elif [[ -f "$SPOTIFY_BACKEND_SETTING" ]]; then
    SPOTIFY_BACKEND=$(<"$SPOTIFY_BACKEND_SETTING")
else
    SPOTIFY_BACKEND="${SPOTIFY_BACKEND:-soloist}"
fi

SPOTIFY_SOLOIST_ACTIVE_FILE="${SPOTIFY_SOLOIST_ACTIVE_FILE:-/tmp/phoniebox_soloist_active}"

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

    if [[ "${SPOTIFY_BACKEND:-soloist}" == "soloist" ]]; then
        spotify_log "Stopping MPD before Soloist playback: ${uri}"
        mpc stop >/dev/null 2>&1 || true

        spotify_log "Activating Soloist Connect device"
        if ! soloist ctl activate; then
            spotify_log "Soloist activation failed for ${uri}"
            return 1
        fi
        spotify_log "Starting Soloist playback: ${uri}"
        if ! soloist ctl play "$uri"; then
            spotify_log "Soloist playback failed for ${uri}"
            return 1
        fi
        if ! touch "$SPOTIFY_SOLOIST_ACTIVE_FILE"; then
            spotify_log "Could not set Soloist active flag"
            return 1
        fi
        return 0
    fi

    if [[ "${SPOTIFY_BACKEND:-soloist}" == "mopidy" ]]; then
        spotify_pause_for_mpd
        spotify_log "Starting legacy Mopidy Spotify playback: ${uri}"
        mpc clear && mpc add "$uri" && mpc play
        return $?
    fi

    printf 'Unsupported SPOTIFY_BACKEND: %s\n' "${SPOTIFY_BACKEND}" >&2
    return 2
}

spotify_pause_for_mpd() {
    if [[ -e "$SPOTIFY_SOLOIST_ACTIVE_FILE" ]]; then
        spotify_log "Pausing Soloist before local MPD playback"
        soloist ctl pause >/dev/null 2>&1 || true
        spotify_clear_active_flag
    fi
}
