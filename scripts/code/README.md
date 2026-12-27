# Code Scripts

Git operations, config management, and credential sync.

## Scripts

### Git Operations

#### git-fetch-background.sh
Async git fetches with cache for dotfiles + workspace.

**Usage:**
```bash
./git-fetch-background.sh
```

**Features:**
- Background fetches
- Cache to avoid redundant operations
- Handles multiple repos

**Triggered by:** Git hooks, cron, or manual.

---

### Bitwarden Credential Sync

#### bw-pull
Sync Bitwarden → local (env + SSH keys).

**Usage:**
```bash
./bw-pull
```

**Synced:**
- `.env` files
- SSH keys
- API tokens

**Backend:** `rbw` (Rust Bitwarden CLI) for env, `bw` for SSH.

---

#### bw-push
Write `~/.env` into the notes of the Bitwarden login « Dotfiles Env », created when absent.

**Usage:**
```bash
./bw-push
```

**Steps:**
- Names the variables added, removed and changed, never a value
- Asks for confirmation, default no
- Creates the login with `rbw add` or updates it with `rbw edit`, then reads it back to check it

Comment lines (`#`) stay local: rbw drops them, and the comparison ignores them and blank lines.
The password of the login is a fixed placeholder. An `.env` without any variable is refused.

**Never edit « Dotfiles Env » in a Bitwarden app:** it gives the entry its own encryption key, and [`rbw edit` then corrupts it](https://github.com/doy/rbw/issues/364), which blocks the whole vault in rbw.
`bw-push` refuses to edit an entry that has its own key, is not a login, or is unclear in the rbw cache: delete it in the app, then re-run `bw-push` to create it again.

---

#### bw-status
Check Bitwarden sync state.

**Usage:**
```bash
./bw-status
```

**Shows:**
- Last sync time
- Unlock status
- Sync conflicts

---

### Support Files

#### .bw-lib.sh
Shared functions for bw-pull/push/status.

**Functions:**
- `ensure_rbw` - Unlock rbw if needed and sync it
- `read_note` - Read the notes of the entry, an absent entry told apart from a failed read
- `env_without_comments` - Drop comment and blank lines from stdin
- `same_env` - Compare two `.env` contents without comment and blank lines

**Not meant to be run directly.**

---

## Workflow

### Daily (automated)
```bash
git-fetch-background.sh  # Keep repos up to date
```

### As needed (manual)
```bash
bw-pull                  # Pull credentials from Bitwarden
bw-push                  # Push credentials to Bitwarden
bw-status                # Check sync state
```
