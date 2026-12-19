# zshrc

My self-updating dotfiles. Only for personal use, open-sourcing for reference. You can take any part of this repo as your own.

## Shell support

- **zsh**: `scripts/zshrc.sh`; background update logic lives in `scripts/includes/init/update.sh`.
- **fish**: `fish/rc.fish`, loaded from `~/.config/fish/config.fish` (or installed with `install-fish`).
- **Nushell**: `nushell/rc.nu`, installed with `install-nushell.nu` (see below).
- **PowerShell**: `powershell.ps1`, installed with `pwsh.install.ps1`.

## Nushell

The Nushell port lives in `nushell/` and mirrors the fish module layout. It targets current stable Nushell on Linux and Windows, including native Windows ARM64; Unix-only features are guarded. The minimum tested release is Nushell **0.117.0**; older releases are not supported.

`nushell/rc.nu` statically sources `nushell/includes/` in this order:

1. `core.nu` — environment variables, `PATH`, and `has`
2. `commands.nu` — aliases and command helpers
3. `navigation.nu` — `z` directory jumping
4. `session.nu` — proxy, SSH/tmux session helpers
5. `git.nu` — git identity and branch/commit helpers
6. `dotenv.nu` — automatic `.env` loading
7. `prompt.nu` — prompt and terminal title
8. `sync.nu` — opt-in config sync
9. `final.nu` — update trigger, extra rc, and final setup

Include files are top-level and self-contained (no module exports).

### Install

From a checkout, with Nushell installed:

```sh
nu -n install-nushell.nu
```

`-n`/`--no-config-file` makes the installer run without loading user config or startup files, so installation cannot execute existing startup code. The installer:

- writes an autoload stub to `autoload/zshrc.nu` in Nushell's user config directory (for example `~/.config/nushell/autoload/zshrc.nu` on Linux, `$XDG_CONFIG_HOME/nushell/autoload/zshrc.nu` when `XDG_CONFIG_HOME` is set, or `%APPDATA%\nushell\autoload\zshrc.nu` on Windows);
- writes a path-safe `source` line pointing at this checkout's `nushell/rc.nu`, including checkouts with spaces, quotes, backslashes, dollar signs, Unicode, or Windows path names;
- creates only user files, needs no admin privileges, and is idempotent (re-running when the checkout path is unchanged is a no-op; after moving the checkout it updates the stub);
- refuses to overwrite or remove an existing `autoload/zshrc.nu` it does not manage.

Nushell loads the autoload stub during normal interactive startup. `nu -c` does not load config or autoload files, so use an interactive Nushell (or source `nushell/rc.nu` explicitly) when testing. To wire it up manually instead, add this to `config.nu`:

```nu
source /path/to/zshrc/nushell/rc.nu
```

Uninstall:

```sh
nu -n install-nushell.nu --uninstall
```

This removes only the managed stub. Moving or deleting the checkout breaks the installed stub; rerun the installer after moving the checkout.

### Safe testing

Use a disposable home and disable background automation when trying the Nushell rc or changing it, so your personal files, network access, and live checkout are not touched:

```sh
tmp="$(mktemp -d)"
HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" XDG_CACHE_HOME="$tmp/home/.cache" \
    NURC_UPDATE_DISABLED=1 NURC_SYNC_DISABLED=1 NURC_SESSION_DISABLED=1 \
    nu -n install-nushell.nu

# Repeat the same environment for the interactive check; `nu -c` does not load
# config/autoload, so use an interactive session or source nushell/rc.nu.
HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" XDG_CACHE_HOME="$tmp/home/.cache" \
    NURC_UPDATE_DISABLED=1 NURC_SYNC_DISABLED=1 NURC_SESSION_DISABLED=1 \
    nu -i
```

On Windows, point `USERPROFILE`/`APPDATA` (or the test account's profile) at a disposable directory and use the same disable flags. Keep `NURC_SYNC_ENABLED` off during trials unless you intentionally want symlinks/backups created under that home; do not run update or sync checks against a live repo/profile.

### Environment and flags

Set by `nushell/includes/core.nu`:

- `NURC_DIR` — absolute path to this checkout's `nushell/` directory.
- `ZSHRC_ROOT` — absolute path to the checkout root.
- `SCR` — absolute path to the scripts directory; defaults to `$ZSHRC_ROOT/scripts` unless already set.
- `BASEDIR` — absolute path to the checkout root; defaults to `$ZSHRC_ROOT` unless already set.

Shared with the fish and PowerShell ports:

- `GIT_USER`, `GIT_EMAIL` — per-shell Git identity, set by `git-id` and used by the git wrapper and prompt.
- `NURC_PROXY` — `host:port` proxy string set by `setproxy` and shown in the prompt.

Opt-in and disable flags:

- `NURC_SYNC_ENABLED=1` — opt in to interactive config sync (same `config-sync/` sources as fish). Config sync is off by default. Existing non-symlink targets are moved to `<target>.bak` (or `.bak.N`) before linking, so user data is kept; on Windows the Weasel Rime helper uses a junction and the same non-clobbering backup behavior.
- `NURC_SYNC_DISABLED=1` — suppress config sync even when `NURC_SYNC_ENABLED=1`.
- `NURC_UPDATE_DISABLED=1` or `ZSHRC_UPDATE_DISABLED=1` — suppress the background update check. On Windows, `PWSHRC_UPDATE_DISABLED=1` also suppresses the PowerShell updater.
- `NURC_SESSION_DISABLED=1` — suppress automatic SSH/tmux session handling.
- `NURC_DOTENV_QUIET=1` (also `DOTENV_QUIET=1`, `ZSHRC_DOTENV_QUIET=1`, or `FISHRC_DOTENV_QUIET=1`) — silence `.env` load/unload notices.

### User commands

Nushell-specific ports include `setproxy`, `z`, `git-id`/`git-ida`, `br`/`bru`/`brup`, `git-env`/`git-unenv` (activate/deactivate the Nushell overlay in interactive shells, adding common git subcommands such as `add`, `branch`, `checkout`, `commit`, `diff`, and `st`), `dotenv-auto {on|off|status}`, `dotenv {status|reload|unload|on|off}`, and `prompt-reset`, alongside the shared aliases/helpers from the fish port. `~/extra.rc.nu` is sourced last when present.

### Scope

- Ported from the fish modules: core environment/`PATH`/`has`, aliases and command helpers, `z` navigation (including `.z` fallback and zoxide), proxy/SSH/tmux session behavior, git helpers including the `git-env` overlay, dotenv auto-sourcing, prompt/title, opt-in config sync with backups, update check, and the `~/extra.rc.nu` hook.
- `git-env-auto` remains fish-only and is intentionally not included.
- zsh-only plugins and macOS-only setup are not ported. Nushell builtins (`ls`, `open`, `rm`, etc.) are preserved rather than aliased to Unix tools.
- Unix-only tools such as tmux and sudo wrappers are gated by platform and command availability; Windows uses native paths and adapters instead of assuming POSIX utilities.
- The background updater is best-effort and non-blocking: on Unix it reuses the existing zsh updater when `zsh` is available; on Windows it reuses the shared PowerShell updater through an isolated helper without sourcing the full PowerShell profile. Config sync and updater automation respect the disable flags above.
