# Fedora Zsh configuration managed with GNU Stow (`fedora/zsh/`).

# Path to your Oh My Zsh installation.
export ZSH="$HOME/.oh-my-zsh"

COMPLETION_WAITING_DOTS="true"
ZSH_THEME="robbyrussell"

plugins=(git vi-mode zsh-autosuggestions zsh-syntax-highlighting)
VI_MODE_SET_CURSOR=true

source "$ZSH/oh-my-zsh.sh"

# ---------------------------------------------------------------------------
# Environment and PATH
# ---------------------------------------------------------------------------
# Initialise Homebrew.
eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv zsh)"

export PATH="$HOME/.local/bin:$PATH"
export PATH="$HOME/go/bin:$PATH"
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"

# ---------------------------------------------------------------------------
# Tooling and prompt
# ---------------------------------------------------------------------------
# Starship and LazyGit follow this machine's active theme, saved by set-theme;
# this file names none. Exports STARSHIP_CONFIG and LG_CONFIG_FILE.
eval "$("${${(%):-%x}:A:h}/../scripts/set-theme" --env)"
eval "$(starship init zsh)"

# ---------------------------------------------------------------------------
# Node.js (nvm)
# ---------------------------------------------------------------------------
# Load nvm and automatically switch the Node version on directory change when
# an .nvmrc file is present.
export NVM_DIR="$HOME/.nvm"
if [ -s "$NVM_DIR/nvm.sh" ]; then
  \. "$NVM_DIR/nvm.sh"
  [ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"

  autoload -U add-zsh-hook

  load-nvmrc() {
    local nvmrc_path
    nvmrc_path="$(nvm_find_nvmrc)"

    if [ -n "$nvmrc_path" ]; then
      local nvmrc_node_version
      nvmrc_node_version=$(nvm version "$(cat "${nvmrc_path}")")

      if [ "$nvmrc_node_version" = "N/A" ]; then
        nvm install
      elif [ "$nvmrc_node_version" != "$(nvm version)" ]; then
        nvm use
      fi
    elif [ -n "$(PWD=$OLDPWD nvm_find_nvmrc)" ] && [ "$(nvm version)" != "$(nvm version default)" ]; then
      echo "Reverting to nvm default version"
      nvm use default
    fi
  }

  add-zsh-hook chpwd load-nvmrc
  load-nvmrc
fi

# ---------------------------------------------------------------------------
# Aliases
# ---------------------------------------------------------------------------
alias adb-devices='adb devices -l'
alias adb-kill='adb emu kill'
alias adb-log='adb logcat -v color'
alias adb-restart='adb kill-server && adb start-server'
alias avd-list='emulator -list-avds'
alias docker-cleanup="~/docker-cleanup.sh"
alias emu-tablet='nohup emulator -avd Pixel_Tablet >/dev/null 2>&1 &!'
alias emu-tablet-cold='nohup emulator -avd Pixel_Tablet -no-snapshot-load >/dev/null 2>&1 &!'
alias lzd="lazydocker"
alias lzg="lazygit"
alias nv="nvim"
alias studio='nohup "$HOME/.local/share/android-studio/bin/studio" >/dev/null 2>&1 &!'
alias update-system="~/update-system.sh"
alias wd-settings='waydroid app launch com.android.settings'
alias wd-stop='waydroid session stop'

# ---------------------------------------------------------------------------
# Key bindings
# ---------------------------------------------------------------------------
bindkey jj vi-cmd-mode

# ---------------------------------------------------------------------------
# SDKMAN
# ---------------------------------------------------------------------------
# Initialise SDKMAN. This block must remain at the end of the file for SDKMAN
# to function correctly.
export SDKMAN_DIR="$HOME/.sdkman"
[[ -s "$HOME/.sdkman/bin/sdkman-init.sh" ]] && source "$HOME/.sdkman/bin/sdkman-init.sh"
