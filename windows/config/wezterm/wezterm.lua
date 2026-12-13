-- Ported from fedora/config/kitty/base.conf so both machines share one keymap.
local wezterm = require 'wezterm'
local act = wezterm.action
local config = wezterm.config_builder()

config.default_prog = { 'pwsh', '-NoLogo' }

-- WezTerm bundles JetBrains Mono and falls back to its bundled Nerd Font symbols.
config.font = wezterm.font 'JetBrains Mono'
config.font_size = 10
-- shortcut: fixed to the default theme, set-theme does not reach WezTerm yet.
config.color_scheme = 'Catppuccin Macchiato'

config.window_background_opacity = 0.95
config.window_padding = { left = 8, right = 8, top = 8, bottom = 8 }

config.tab_bar_at_bottom = true
config.use_fancy_tab_bar = false

-- tmux-style leader (Ctrl+s) navigation, splits, and tabs
config.leader = { key = 's', mods = 'CTRL', timeout_milliseconds = 1000 }

local split_right = act.SplitHorizontal { domain = 'CurrentPaneDomain' }
local split_down = act.SplitVertical { domain = 'CurrentPaneDomain' }

config.keys = {
  { key = 'h', mods = 'LEADER', action = act.ActivatePaneDirection 'Left' },
  { key = 'j', mods = 'LEADER', action = act.ActivatePaneDirection 'Down' },
  { key = 'k', mods = 'LEADER', action = act.ActivatePaneDirection 'Up' },
  { key = 'l', mods = 'LEADER', action = act.ActivatePaneDirection 'Right' },

  { key = '%', mods = 'LEADER|SHIFT', action = split_right },
  { key = '|', mods = 'LEADER|SHIFT', action = split_right },
  { key = '"', mods = 'LEADER|SHIFT', action = split_down },
  { key = '-', mods = 'LEADER', action = split_down },

  { key = 'H', mods = 'LEADER|SHIFT', action = act.AdjustPaneSize { 'Left', 3 } },
  { key = 'J', mods = 'LEADER|SHIFT', action = act.AdjustPaneSize { 'Down', 3 } },
  { key = 'K', mods = 'LEADER|SHIFT', action = act.AdjustPaneSize { 'Up', 3 } },
  { key = 'L', mods = 'LEADER|SHIFT', action = act.AdjustPaneSize { 'Right', 3 } },

  { key = 'z', mods = 'LEADER', action = act.TogglePaneZoomState },
  { key = 'x', mods = 'LEADER', action = act.CloseCurrentPane { confirm = true } },

  { key = 'c', mods = 'LEADER', action = act.SpawnTab 'CurrentPaneDomain' },
  { key = 'n', mods = 'LEADER', action = act.ActivateTabRelative(1) },
  { key = 'p', mods = 'LEADER', action = act.ActivateTabRelative(-1) },
  {
    key = ',',
    mods = 'LEADER',
    action = act.PromptInputLine {
      description = 'Tab title',
      action = wezterm.action_callback(function(window, _, line)
        if line then
          window:active_tab():set_title(line)
        end
      end),
    },
  },
  { key = '&', mods = 'LEADER|SHIFT', action = act.CloseCurrentTab { confirm = true } },

  { key = 'r', mods = 'LEADER', action = act.ReloadConfiguration },
  { key = 's', mods = 'LEADER|CTRL', action = act.SendKey { key = 's', mods = 'CTRL' } },
}

for i = 1, 9 do
  table.insert(config.keys, { key = tostring(i), mods = 'LEADER', action = act.ActivateTab(i - 1) })
end

return config
