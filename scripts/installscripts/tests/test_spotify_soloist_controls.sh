#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT

SPOTIFY_SOLOIST_ACTIVE_FILE="${TEST_DIR}/soloist-active"
source "${SCRIPT_DIR}/../../inc.spotifySoloist.sh"

MOCK_NOW='{"status":"playing","item":{"uri":"spotify:track:test"},"is_active":true}'
MOCK_CTL_EXIT=0
MOCK_MPD_STATUS='[stopped]'

spotify_ctl() {
    [[ "$MOCK_CTL_EXIT" -eq 0 ]] || return "$MOCK_CTL_EXIT"
    printf '%s' "$MOCK_NOW"
}

mpc() {
    printf '%s' "$MOCK_MPD_STATUS"
}

assert_active() {
    local expected="$1"
    local name="$2"
    local actual=inactive

    if spotify_is_active; then
        actual=active
    fi
    if [[ "$actual" != "$expected" ]]; then
        printf 'FAIL: %s: expected %s, got %s\n' "$name" "$expected" "$actual" >&2
        return 1
    fi
    printf 'PASS: %s\n' "$name"
}

assert_active active 'direct Spotify Connect playback is detected'

MOCK_NOW='{"status":"paused","item":{"uri":"spotify:track:test"},"is_active":true}'
assert_active active 'paused Spotify Connect playback remains controllable'

MOCK_MPD_STATUS='[playing]'
assert_active inactive 'active local MPD playback takes precedence over paused Soloist'

MOCK_MPD_STATUS='[stopped]'
MOCK_CTL_EXIT=1
assert_active inactive 'unavailable Soloist falls back to MPD'

touch "$SPOTIFY_SOLOIST_ACTIVE_FILE"
assert_active active 'Phoniebox-started Soloist playback uses its active marker'
