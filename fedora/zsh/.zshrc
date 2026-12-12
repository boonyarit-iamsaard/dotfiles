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
alias docker-cleanup="~/docker-cleanup.sh"
alias lzd="lazydocker"
alias lzg="lazygit"
alias nv="nvim"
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
