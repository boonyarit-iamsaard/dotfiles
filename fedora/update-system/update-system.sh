#!/bin/zsh

# Update system and development tooling, leaving pinned tool versions unchanged.
source "${0:A:h:h}/scripts/lib/step-runner.zsh"

log_info "Starting System Update Process..."

if command -v dnf &> /dev/null; then
    log_info "Detected 'dnf' package manager. Checking sudo permissions..."
    group_begin "DNF maintenance"
    if ! precondition "Sudo authentication" sudo -v; then
        log_error "Sudo authentication failed. Skipping DNF update."
    fi
    step error "Upgrading DNF packages" sudo dnf upgrade --refresh -y
    step error "Autoremoving unused packages" sudo dnf autoremove -y
    step error "Cleaning DNF cache" sudo dnf clean all
    if command -v journalctl &> /dev/null; then
        step warn "Vacuuming systemd journal logs older than 14 days" sudo journalctl --vacuum-time=14d
    else
        step_skip "Vacuuming systemd journal logs" "'journalctl' command not found. Skipping systemd journal cleanup."
    fi
    group_end
else
    step_skip "DNF maintenance" "'dnf' command not found. Skipping DNF update."
fi

# Pinned Homebrew formulas (including Go) are upgraded explicitly when needed.
if command -v brew &> /dev/null; then
    log_info "Detected 'brew' package manager. Updating..."
    log_info "Pinned Homebrew formulas such as Go are skipped by routine upgrades."
    step error "Upgrading Homebrew packages" brew upgrade
    step error "Cleaning Homebrew" brew cleanup --prune=all
else
    step_skip "Homebrew update" "'brew' command not found. Skipping Homebrew update."
fi

NODE_TOOLCHAIN="${NODE_TOOLCHAIN:-${0:A:h:h}/scripts/set-node-toolchain}"
if [[ -x "$NODE_TOOLCHAIN" ]]; then
    step warn "Updating Node.js toolchain" "$NODE_TOOLCHAIN"
else
    step_skip "Updating Node.js toolchain" "Node toolchain script not found at $NODE_TOOLCHAIN. Skipping."
fi

# This script does not source .zshrc; SDKMAN supplies sdk through its init script.
# Candidate versions (JDK, Maven) stay pinned and are upgraded manually.
SDKMAN_INIT="${SDKMAN_DIR:-$HOME/.sdkman}/bin/sdkman-init.sh"
if [[ -s "$SDKMAN_INIT" ]]; then
    log_info "Detected SDKMAN. Updating the tool and flushing caches..."
    source "$SDKMAN_INIT"
    step warn "Updating SDKMAN" sdk selfupdate
    step warn "Flushing SDKMAN temp, archive, and metadata caches" sdk flush
else
    step_skip "SDKMAN update" "SDKMAN not found. Skipping SDKMAN update."
fi

SKILLS_UPDATER="${SKILLS_UPDATER:-${0:A:h:h}/scripts/update-skills}"
if [[ -x "$SKILLS_UPDATER" ]]; then
    step warn "Updating shared agent skills" "$SKILLS_UPDATER"
else
    step_skip "Updating shared agent skills" "Skills updater not found at $SKILLS_UPDATER. Skipping."
fi

PLUGINS_SYNC="${PLUGINS_SYNC:-${0:A:h:h}/scripts/sync-agent-plugins}"
if [[ -x "$PLUGINS_SYNC" ]]; then
    step warn "Updating agent plugins" "$PLUGINS_SYNC"
else
    step_skip "Updating agent plugins" "Plugin sync not found at $PLUGINS_SYNC. Skipping."
fi

steps_finish "System update process finished."
exit $?
