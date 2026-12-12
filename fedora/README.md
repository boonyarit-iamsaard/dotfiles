# Fedora dotfiles

Personal Fedora Workstation shell and tooling setup managed with GNU Stow.

## Prerequisites

Install GNU Stow and upstream `nvm` (without letting the installer edit
`~/.zshrc`):

```bash
brew install stow lazygit starship
PROFILE=/dev/null curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | PROFILE=/dev/null bash
```

## Git, Zsh, Bin, Starship, LazyGit, and kitty (GNU Stow)

The `git` Stow package links `~/.gitconfig` to `fedora/git/.gitconfig`, which
includes `~/dotfiles/shared/gitconfig` (`core.symlinks=true`) and then
`~/.gitconfig.local` for identity and machine-only settings. The checkout must
live at `~/dotfiles`.

On an existing machine, move your unmanaged `~/.gitconfig` to
`~/.gitconfig.local` (or merge into it if it already exists), back up
`~/.zshrc`, and move any unmanaged `~/.config/kitty/kitty.conf` and
`~/.config/kitty/current-theme.conf` aside before stowing and running
`set-theme`:

```bash
mv -n ~/.gitconfig ~/.gitconfig.local
mkdir -p ~/.local/state/dotfiles/backups/kitty.pre-stow
mv -n ~/.zshrc ~/.local/state/dotfiles/backups/zshrc.pre-stow
mv -n ~/.config/kitty/kitty.conf ~/.config/kitty/current-theme.conf ~/.local/state/dotfiles/backups/kitty.pre-stow/
cd ~/dotfiles/fedora
stow --no-folding --restow --target="$HOME/.config" config
stow --restow --target="$HOME" git zsh bin
~/dotfiles/fedora/scripts/set-theme
```

On a fresh machine, run the Stow commands without moving `~/.gitconfig`, then
set local Git identity:

```bash
git config --file ~/.gitconfig.local user.name "Your Name"
git config --file ~/.gitconfig.local user.email "you@example.com"
```

Verify Git includes:

```bash
git config --show-origin --get core.symlinks
git config --show-origin --get user.name
```

## Node.js toolchain

`manifests/node-toolchain.json` declares the active Node.js major release
(`24`), and the root `package.json` pins `pnpm` via Corepack.

Apply or update to the latest patch on the declared release line:

```bash
~/dotfiles/fedora/scripts/set-node-toolchain
```

This installs the latest `v24.x.y` via `nvm`, sets it as the `nvm` `default`
alias, prunes older `24.x` versions, runs `corepack enable`, and links
`~/.local/bin/node` to the active default `node` binary so GUI apps and
non-interactive tools find it on `PATH`.

Verify without making changes:

```bash
~/dotfiles/fedora/scripts/set-node-toolchain --check
```

## Themes (Starship, LazyGit, and kitty)

The active theme choice stays outside the checkout at
`${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/theme` (default:
`catppuccin-macchiato`):

- **Starship:** `set-theme --env` sets `STARSHIP_CONFIG` to the stowed
  `~/.config/starship.<theme>.toml` symlink (from `shared/themes/starship/`),
  and `zsh/.zshrc` initializes the prompt with `starship init zsh`.
- **LazyGit:** uses the shared base config (`shared/config/lazygit/config.yml`)
  and selects the active theme via `LG_CONFIG_FILE` in `zsh/.zshrc`.
- **kitty:** `set-theme` generates `~/.config/kitty/kitty.conf` to include the
  stowed `base.conf` (`config/kitty/base.conf`) and the active theme under
  `themes/`. Press `Ctrl+Shift+F5` in kitty to reload its config after
  switching.

```bash
set-theme --list                # list available themes (* marks active)
set-theme catppuccin-mocha      # switch and save theme
set-theme --check               # verify links, kitty.conf, STARSHIP_CONFIG, and LG_CONFIG_FILE
```

Run the unit tests from `fedora/`:

```bash
python3 -m unittest discover -s scripts -p 'test_*.py'
```
