#!/bin/bash
# Shared functions for bw-* scripts

ENV_FILE="$HOME/.env"
BW_ITEM_SECRETS="Dotfiles Env"

# Source env for overridable config
source "$HOME/.env" 2>/dev/null || true

RECREATE_ADVICE="Delete '$BW_ITEM_SECRETS' in the Bitwarden app, then re-run bw-push to create it again"

# rbw add and rbw edit drop the lines starting with # and the outer blank lines
env_without_comments() {
    LC_ALL=C sed -e '/^#/d' -e '/^[[:space:]]*$/d'
}

same_env() {
    [[ "$(printf '%s\n' "$1" | env_without_comments)" == "$(printf '%s\n' "$2" | env_without_comments)" ]]
}

# Sets note_content. Returns 2 when the entry is absent, 1 with the error printed on any other failure
read_note() {
    local error
    if note_content=$(rbw get --field notes "$BW_ITEM_SECRETS" 2>/dev/null) && [[ -n "$note_content" ]]; then
        return 0
    fi
    error=$(rbw get --field notes "$BW_ITEM_SECRETS" 2>&1 >/dev/null) || true
    [[ "$error" == *": no entry found" ]] && return 2
    # rbw exits 0 without a word on a login whose notes are empty or cannot be decrypted
    [[ -n "$error" ]] || error="no readable notes. $RECREATE_ADVICE"
    echo "❌ Cannot read '$BW_ITEM_SECRETS': $error" >&2
    return 1
}

ensure_rbw() {
    if ! rbw unlocked &>/dev/null; then
        echo "🔐 rbw locked. Unlocking..."
        rbw unlock
    fi
    local sync_err
    sync_err=$(rbw sync 2>&1) && return 0
    # rbw reports a revoked refresh token (invalid_grant) as a missing access_token JSON field
    if [[ "$sync_err" == *"access_token"* ]]; then
        echo "🔄 Bitwarden session revoked. Purging local cache and logging in again..."
        rbw purge && rbw login && sync_err=$(rbw sync 2>&1) && return 0
    fi
    echo "⚠ rbw sync failed: $sync_err" >&2
    return 1
}
