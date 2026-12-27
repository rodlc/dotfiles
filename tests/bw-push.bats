#!/usr/bin/env bats
# Tests for bw-push, and for the comparison it shares with bw-pull and bw-status

setup() {
    export TEST_TMPDIR=$(mktemp -d)
    export HOME="$TEST_TMPDIR/home"
    export STUB_DIR="$TEST_TMPDIR/stubs"
    export NOTE="$TEST_TMPDIR/note"
    export RBW_LOG="$TEST_TMPDIR/rbw.log"
    export MARKER="$HOME/.env.bw-synced"
    export PATH="$STUB_DIR:$PATH"
    unset MOCK_RBW_EDIT
    mkdir -p "$HOME" "$STUB_DIR"
    touch "$RBW_LOG"

    cat > "$STUB_DIR/rbw" << 'EOSTUB'
#!/bin/bash
echo "$*" >> "$RBW_LOG"
case "$1" in
    unlocked|sync)
        exit 0
        ;;
    get)
        [[ "$2" == "Dotfiles Env" && -f "$NOTE" ]] || exit 1
        cat "$NOTE"
        ;;
    edit)
        [[ "$2" == "Dotfiles Env" && -f "$NOTE" ]] || exit 1
        [[ "${MOCK_RBW_EDIT:-}" == "fail" ]] && { echo "rbw edit: stub failure" >&2; exit 1; }
        content=$(grep -v '^#' | sed '/./,$!d')
        [[ "${MOCK_RBW_EDIT:-}" == "truncate" ]] && content=$(head -n 1 <<< "$content")
        printf '%s\n' "$content" > "$NOTE"
        ;;
    *)
        exit 1
        ;;
esac
EOSTUB

    cat > "$STUB_DIR/editor" << 'EOSTUB'
#!/bin/bash
touch "$TEST_TMPDIR/editor_opened"
EOSTUB
    chmod +x "$STUB_DIR/rbw" "$STUB_DIR/editor"
    export EDITOR="$STUB_DIR/editor" VISUAL="$STUB_DIR/editor"

    printf 'FOO=bar\nBAZ=qux\n' > "$HOME/.env"
    cp "$HOME/.env" "$NOTE"
}

teardown() {
    rm -rf "$TEST_TMPDIR"
}

# Runs a script with the given answer on stdin
run_script() {
    run /bin/bash -c 'printf "%s\n" "$2" | /bin/bash "$1"' _ "${BATS_TEST_DIRNAME}/../scripts/code/$1" "${2:-}"
}

# Functions, because bash 3.2 does not stop a test on a failing [[ ]] or on a negated command
output_has() {
    grep -qF -- "$1" <<< "$output" || { echo "missing: $1"; echo "$output"; return 1; }
}

output_lacks() {
    if grep -qF -- "$1" <<< "$output"; then echo "unexpected: $1"; echo "$output"; return 1; fi
}

# Names listed under a group heading, on one line
group_is() {
    local names
    names=$(awk -v heading="$1:" '$0 == heading { on = 1; next } /^[^ ]/ || /^$/ { on = 0 } on { print $1 }' <<< "$output" | xargs)
    [ "$names" = "$2" ] || { echo "$1: got '$names', expected '$2'"; echo "$output"; return 1; }
}

nothing_written() {
    if grep -q '^edit' "$RBW_LOG"; then echo "rbw edit was called"; return 1; fi
    [ ! -e "$MARKER" ]
}

editor_not_opened() {
    [ ! -e "$TEST_TMPDIR/editor_opened" ]
}

@test "in sync: says so and touches the marker" {
    run_script bw-push
    [ "$status" -eq 0 ]
    output_has "✅ .env in sync"
    [ -e "$MARKER" ]
}

@test "in sync apart from comments and blank lines: no write" {
    printf '# header\n\nFOO=bar\n\n# note\nBAZ=qux\n\n' > "$HOME/.env"
    run_script bw-push yes
    [ "$status" -eq 0 ]
    output_has "✅ .env in sync"
    [ "$(grep -c '^edit' "$RBW_LOG")" -eq 0 ]
    [ -e "$MARKER" ]
}

@test "names added, removed and changed variables without any value" {
    printf 'KEEP=same-value\nGONE=gone-value\nexport TOKEN=old-value\n' > "$NOTE"
    printf 'KEEP=same-value\nexport TOKEN=new-value\nexport FRESH=fresh-value\n' > "$HOME/.env"
    run_script bw-push no
    group_is Added FRESH
    group_is Removed GONE
    group_is Changed TOKEN
    output_lacks "KEEP"
    output_lacks "-value"
    editor_not_opened
}

@test "a change in a continuation line counts for its variable and is not printed" {
    printf 'PEM="first\nAbCdEf==\nLOOKS_LIKE=name\nlast"\nAFTER=1\n' > "$NOTE"
    printf 'PEM="first\nGhIjKl==\nSEEMS_LIKE=name\nlast"\nAFTER=1\n' > "$HOME/.env"
    run_script bw-push no
    group_is Changed PEM
    group_is Added ""
    group_is Removed ""
    for fragment in AbCdEf GhIjKl LOOKS_LIKE SEEMS_LIKE first last AFTER; do
        output_lacks "$fragment"
    done
}

@test "an apostrophe in a trailing comment does not hide the next variables" {
    printf "FOO=bar # don't touch\nBAZ=qux\n" > "$NOTE"
    printf "FOO=bar # don't touch\nBAZ=other\n" > "$HOME/.env"
    run_script bw-push no
    group_is Changed BAZ
}

@test "a different order alone is reported without any variable" {
    printf 'BAZ=qux\nFOO=bar\n' > "$HOME/.env"
    run_script bw-push no
    group_is Changed ""
    output_has "order"
    nothing_written
}

@test "anything but yes writes nothing" {
    echo 'NEW=1' >> "$HOME/.env"
    cp "$NOTE" "$TEST_TMPDIR/note_before"
    for answer in "" n no yesterday; do
        run_script bw-push "$answer"
        [ "$status" -eq 0 ]
        output_has "Nothing written"
        nothing_written
        cmp "$NOTE" "$TEST_TMPDIR/note_before"
    done
}

@test "end of input counts as a refusal" {
    echo 'NEW=1' >> "$HOME/.env"
    run /bin/bash -c '/bin/bash "$1" < /dev/null' _ "${BATS_TEST_DIRNAME}/../scripts/code/bw-push"
    [ "$status" -eq 0 ]
    output_has "Nothing written"
    nothing_written
}

@test "yes: writes the note, reads it back and touches the marker" {
    printf '# comment\nFOO=changed\n\nNEW="a\nb"\n' > "$HOME/.env"
    run_script bw-push yes
    [ "$status" -eq 0 ]
    output_has "✅ .env in sync"
    [ "$(cat "$NOTE")" = "$(printf 'FOO=changed\n\nNEW="a\nb"')" ]
    [ "$(grep -v -e '^unlocked' -e '^sync' "$RBW_LOG" | tail -n 1)" = "get Dotfiles Env" ]
    [ -e "$MARKER" ]
    editor_not_opened
}

@test "failing rbw edit: error, marker untouched" {
    echo 'NEW=1' >> "$HOME/.env"
    export MOCK_RBW_EDIT=fail
    run_script bw-push yes
    [ "$status" -ne 0 ]
    output_has "❌ rbw edit failed"
    output_lacks "in sync"
    [ ! -e "$MARKER" ]
}

@test "read-back that differs: error, marker untouched" {
    echo 'NEW=1' >> "$HOME/.env"
    export MOCK_RBW_EDIT=truncate
    run_script bw-push yes
    [ "$status" -ne 0 ]
    output_has "❌ The note read back differs"
    output_lacks "in sync"
    [ ! -e "$MARKER" ]
}

@test "empty or variable-less ~/.env never overwrites the note" {
    cp "$NOTE" "$TEST_TMPDIR/note_before"
    for content in '' '\n\n' '# FOO=bar\n' ': text\n'; do
        printf "$content" > "$HOME/.env"
        run_script bw-push yes
        [ "$status" -ne 0 ]
        output_has "no variable"
        nothing_written
        cmp "$NOTE" "$TEST_TMPDIR/note_before"
    done
}

@test "missing note: instruction only" {
    rm "$NOTE"
    run_script bw-push yes
    [ "$status" -eq 0 ]
    output_has "secure note named 'Dotfiles Env'"
    nothing_written
    editor_not_opened
}

@test "bw-pull ignores a difference made only of comments" {
    printf '# header\n\nFOO=bar\nBAZ=qux\n' > "$HOME/.env"
    run_script bw-pull
    [ "$status" -eq 0 ]
    output_has "✅ .env in sync"
    editor_not_opened
}

@test "bw-pull still reports a changed variable" {
    printf 'FOO=other\nBAZ=qux\n' > "$HOME/.env"
    run_script bw-pull
    output_has "Bitwarden ≠ local"
    [ ! -e "$MARKER" ]
}

@test "bw-status ignores comments, not a changed variable" {
    printf '# header\n\nFOO=bar\nBAZ=qux\n' > "$HOME/.env"
    run_script bw-status
    output_has "│ ok "
    printf 'FOO=other\nBAZ=qux\n' > "$HOME/.env"
    run_script bw-status
    output_has "│ DIFF "
}
