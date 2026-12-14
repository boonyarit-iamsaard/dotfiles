# Fedora dotfiles

Personal Fedora Workstation shell and tooling setup managed with GNU Stow.

## Prerequisites

Install GNU Stow and upstream `nvm` (without letting the installer edit
`~/.zshrc`):

```bash
brew install stow lazygit starship lazydocker neovim fd fzf tree-sitter-cli gh
PROFILE=/dev/null curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | PROFILE=/dev/null bash
```

## Git, Zsh, Bin, Starship, LazyGit, LazyDocker, Neovim, btop, and kitty (GNU Stow)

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
stow --restow --target="$HOME" git zsh bin docker-cleanup update-system gh-agent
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
- **LazyDocker:** `set-theme` writes `~/.config/lazydocker/config.yml` from
  `config/lazydocker/config.yml` and the active variant under
  `shared/themes/lazydocker/`.
- **Neovim:** `set-theme` generates `~/.config/nvim/lua/active_theme.lua`;
  Catppuccin selects its built-in variant, while Dark 2026 and Default Dark
  Modern import shared specs from `shared/themes/nvim/`.
- **btop:** `set-theme` updates only `color_theme` in `~/.config/btop/btop.conf`
  (preserving user settings), pointing at the stowed `themes/` symlink.
- **kitty:** `set-theme` generates `~/.config/kitty/kitty.conf` to include the
  stowed `base.conf` (`config/kitty/base.conf`) and the active theme under
  `themes/`. `base.conf` also provides tmux-style `Ctrl+s` leader bindings for
  splits, pane navigation, and tabs. Press `Ctrl+Shift+F5` (or `Ctrl+s` then
  `r`) in kitty to reload its config after switching.

```bash
set-theme --list                # list available themes (* marks active)
set-theme catppuccin-mocha      # switch and save theme
set-theme --check               # verify links, kitty.conf, STARSHIP_CONFIG, and LG_CONFIG_FILE
```

Run the unit tests from `fedora/`:

```bash
python3 -m unittest discover -s scripts -p 'test_*.py'
```

## Maintenance scripts

`update-system` (`~/update-system.sh`) and `docker-cleanup`
(`~/docker-cleanup.sh`) share `scripts/lib/step-runner.zsh`: each prints a step
summary and exits 1 when any error-severity step failed (warnings don't affect
the exit status). `update-system` updates DNF, Homebrew (skipping pinned
formulas like Go), Node.js via `set-node-toolchain`, SDKMAN itself (leaving
pinned JDK/Maven unchanged), agent skills, and Claude plugins.

## Go toolchain

Go is installed with Homebrew and pinned so routine `brew upgrade` runs do not
change the local Go version unexpectedly. `zsh/.zshrc` puts `$HOME/go/bin` on
`PATH`.

Install and pin Go, then install the common Go developer tools:

```bash
brew install go
brew pin go
mkdir -p "$HOME/go/bin"
go install golang.org/x/tools/gopls@latest
go install github.com/go-delve/delve/cmd/dlv@latest
go install honnef.co/go/tools/cmd/staticcheck@latest
```

Upgrade Go intentionally and refresh the tools:

```bash
brew unpin go
brew upgrade go
brew pin go
go install golang.org/x/tools/gopls@latest
go install github.com/go-delve/delve/cmd/dlv@latest
go install honnef.co/go/tools/cmd/staticcheck@latest
```

## Java toolchain

Java is managed with SDKMAN (`?rcupdate=false` keeps the installer from
modifying the stowed `~/.zshrc` symlink). Eclipse Temurin (LTS) and Maven are
installed through SDKMAN and pinned by version; upgrades are performed
intentionally. `zsh/.zshrc` keeps the SDKMAN initialization block at the end of
the file.

Install SDKMAN, Eclipse Temurin 21 LTS, and Maven:

```bash
curl -fsSL "https://get.sdkman.io?rcupdate=false" | bash
source "$HOME/.sdkman/bin/sdkman-init.sh"
sdk install java 21.0.11-tem
sdk install maven 3.9.16
sdk current
```

Print the concrete path for an installed JDK (for IDE configuration) or upgrade
intentionally:

```bash
sdk home java 21.0.11-tem
sdk list java
sdk install java 25.0.3-tem
sdk default java 25.0.3-tem
```

## Agent skills

Skills come from one manifest, `shared/skills/skills.json` (see
[shared/skills/README.md](../shared/skills/README.md) and
[ADR 0002](../docs/adr/0002-skills-shared-from-one-manifest.md)):

- Upstream skills from the owner's fork of Matt Pocock's skills, in a read-only
  checkout at `~/workspace/skills`.
- Personal skills (`commit-message`, `edit-prose`, `runbook`, `tutorial`,
  `typescript-house-style`), kept once under `shared/skills/` (`edit-prose`
  links its rules from `~/workspace/personal/humanizer`).
- Vendored skills (`impeccable`, `ponytail`), kept under `shared/skills/vendor/`
  at the pins the manifest records.

The `agents` and `claude` Stow packages hold only flattened, relative symlinks:
into the checkout for upstream skills and into `shared/skills/` for the rest.

Update the checkout and reconcile both consumers with:

```bash
~/dotfiles/fedora/scripts/update-skills
```

Use `--dry-run` to preview changes and `--check` in diagnostics.

### Agent plugins

Claude Code plugins are pinned under `plugins.claude` in
`shared/skills/skills.json`. Sync the pinned marketplace and install/update the
plugin at user scope with:

```bash
~/dotfiles/fedora/scripts/sync-agent-plugins
```

### `gh-agent` wrapper

`gh-agent` installs `~/.local/bin/gh`, which reads a fine-grained token from
`~/.config/gh-agent/token` (and a classic token from
`~/.config/gh-agent/project-token` for `gh project ...`) without keeping `gh`
logged in globally. See `fedora/gh-agent/.local/bin/gh` for token scopes.

## Docker Engine

Fedora ships with Podman, which coexists cleanly with Docker Engine CE (only
`podman-docker` conflicts). Install the official Docker Engine CE repository and
enable the daemon:

```bash
sudo dnf config-manager addrepo --from-repofile=https://download.docker.com/linux/fedora/docker-ce.repo
sudo dnf install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo systemctl enable --now docker
sudo usermod -aG docker "$USER"
```

Log out and back in (or run `newgrp docker`) for group membership to take
effect. Use `docker-cleanup` (`~/docker-cleanup.sh`) to prune containers,
volumes, networks, and builder cache.

### Waydroid alongside Docker

Docker sets the `FORWARD` policy to `DROP`, which blocks Waydroid's `waydroid0`
bridge from reaching the internet (Android reaches the host but nothing beyond).
`waydroid/docker-waydroid.conf` is a `docker.service` drop-in that allows
`waydroid0` in the `DOCKER-USER` chain each time Docker starts. It installs into
`/etc`, so it is not a Stow package:

```bash
sudo install -Dm644 ~/dotfiles/fedora/waydroid/docker-waydroid.conf /etc/systemd/system/docker.service.d/waydroid.conf
sudo systemctl daemon-reload && sudo systemctl restart docker
sudo ~/dotfiles/fedora/waydroid/check-network
```

`check-network` pings the gateway, an IP, and a hostname from inside Android,
prints the host's forward and NAT rules, and exits 1 if any check fails.

## Android Studio and Emulator

Android Studio is installed from the official Linux tarball into
`~/.local/share/android-studio` with a desktop entry at
`~/.local/share/applications/android-studio.desktop`, and the Android SDK lives
at `~/Android/Sdk`.

`zsh/.zshrc` exports `ANDROID_HOME="$HOME/Android/Sdk"` and adds
`cmdline-tools/latest/bin`, `platform-tools`, and `emulator` (`sdkmanager`,
`avdmanager`, `adb`, `emulator`) to `PATH`, along with aliases:

- `studio` — launch Android Studio detached
- `avd-list` — list configured AVDs
- `emu-tablet` / `emu-tablet-cold` — start the `Pixel_Tablet` AVD (normal or
  cold boot)
- `adb-devices`, `adb-log`, `adb-restart`, `adb-kill` — common `adb` shortcuts

To create or recreate the `Pixel_Tablet` AVD (with Google Play Store) and verify
KVM hardware acceleration:

```bash
sdkmanager --sdk_root="$HOME/Android/Sdk" "platform-tools" "emulator" "platforms;android-36" "build-tools;36.1.0" "system-images;android-36;google_apis_playstore;x86_64"
echo "no" | avdmanager create avd --name "Pixel_Tablet" --package "system-images;android-36;google_apis_playstore;x86_64" --device "pixel_tablet"
emulator -accel-check
```
