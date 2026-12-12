# Fedora dotfiles agent guide

The `fedora/` folder configures a Fedora Workstation developer environment. Do
not add macOS, Windows, or WSL setup to it. Paths below are relative to
`fedora/`; repository-wide rules live in the root [AGENTS.md](../AGENTS.md).

## Canonical workflow

- `manifests/node-toolchain.json` is the source of truth for the active Node.js
  release line; the root `package.json` pins pnpm for Corepack.
- `scripts/set-node-toolchain` idempotently installs the declared Node.js
  release via `nvm`, prunes older versions on that release line, enables
  Corepack, maintains `~/.local/bin/node`, and verifies `node`, `corepack`, and
  `pnpm`. Pass `--check` to verify without modifying anything.
- `git/`, `zsh/`, `bin/`, `docker-cleanup/`, `update-system/`, `gh-agent/`,
  `agents/`, and `claude/` are GNU Stow packages targeting `$HOME`; `config/` is
  a GNU Stow package targeting `$HOME/.config` (stowed with `--no-folding`).
- `waydroid/` is not a Stow package: `docker-waydroid.conf` installs into
  `/etc/systemd/system/docker.service.d/` (see the README's Docker Engine
  section), and `check-network` runs from the checkout with `sudo`.
- `scripts/update-skills` reconciles `agents/.agents/skills` and
  `claude/.claude/skills` from `shared/skills/skills.json` and
  `~/workspace/skills` (`--check` verifies without modifying anything).
- `scripts/sync-agent-plugins` installs and updates the Claude Code plugins
  pinned in `shared/skills/skills.json`.
- `scripts/set-theme` manages this machine's active theme state outside the
  checkout (`${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/theme`), exports
  `STARSHIP_CONFIG` and `LG_CONFIG_FILE` on shell startup (`--env`), updates
  `color_theme` in `~/.config/btop/btop.conf`, and generates
  `~/.config/lazydocker/config.yml`, `~/.config/nvim/lua/active_theme.lua`, and
  `~/.config/kitty/kitty.conf` from their tracked bases.
- `git/.gitconfig` includes `~/dotfiles/shared/gitconfig` for `core.symlinks`
  and `~/.gitconfig.local` for machine-local identity and settings.

## Prerequisites

- Fedora Workstation with `zsh`, Oh My Zsh, Homebrew
  (`/home/linuxbrew/.linuxbrew`), and `python3`.
- GNU Stow (`brew install stow`).
- Upstream `nvm` installed at `~/.nvm` (`~/.nvm/nvm.sh`).

## Constraints

- Keep scripts safe to run repeatedly (`scripts/set-node-toolchain` and Stow).
- Never overwrite or remove an unmanaged user file (back it up or move it aside
  first, and fail clearly if `~/.local/bin/node` is an unmanaged regular file).
- Keep personal Git settings in `~/.gitconfig.local`, never in `git/.gitconfig`.
- Do not enable `set -u` around `nvm.sh` or `nvm` calls.

## Required verification

After changing manifests, scripts, or Stow packages in `fedora/`:

1. Run `bash -n scripts/set-node-toolchain`,
   `zsh -n zsh/.zshrc update-system/update-system.sh docker-cleanup/docker-cleanup.sh`,
   and `zsh -n scripts/sync-agent-plugins`.
2. Run `python3 -m unittest discover -s scripts -p 'test_*.py'`.
3. Run `scripts/set-node-toolchain --check`, `set-theme --check`, and
   `scripts/update-skills --check`.
4. Verify managed links
   (`readlink ~/.zshrc ~/.gitconfig ~/.config/lazygit/config.yml ~/.config/kitty/base.conf ~/.config/starship.catppuccin-macchiato.toml ~/.local/bin/set-theme CLAUDE.md`)
   and `git config --show-origin --get core.symlinks`.
5. After changing JSON, JSONC, or Markdown, run `pnpm install --frozen-lockfile`
   and `pnpm format:check` from the repo root, then `git diff --check`.
