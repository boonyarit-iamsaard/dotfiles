-- Keymap mirrors fedora/config/kitty/base.conf by hand; update both together.
local wezterm = require 'wezterm'
local act = wezterm.action
local config = wezterm.config_builder()

config.default_prog = { 'pwsh', '-NoLogo' }

-- First installed font wins; JetBrains Mono is bundled with WezTerm as the last resort.
-- weight is optional: Thin, ExtraLight, Light, Regular, Medium, DemiBold, Bold, ...
config.font = wezterm.font_with_fallback {
  { family = 'OpenMono Nerd', weight = 'Regular' },
  { family = 'JetBrainsMono Nerd Font Mono', weight = 'Regular' },
  { family = 'JetBrains Mono', weight = 'Regular' },
}
config.font_size = 10
-- Follow set-theme's saved theme (ADR 0004) using the linked Windows Terminal scheme.
local function read_file(path)
  local file = io.open(path, 'r')
  if not file then
    return nil
  end
  local text = file:read 'a'
  file:close()
  return text
end

local theme_path = os.getenv 'LOCALAPPDATA' .. '\\dotfiles\\theme'
wezterm.add_to_config_reload_watch_list(theme_path)
local theme = (read_file(theme_path) or ''):match '^%s*(%S+)' or 'catppuccin-macchiato'
local scheme_json = read_file(
  os.getenv 'LOCALAPPDATA' .. '\\Microsoft\\Windows Terminal\\Fragments\\dotfiles\\' .. theme .. '.json'
)
if scheme_json then
  local s = wezterm.json_parse(scheme_json).schemes[1]
  config.colors = {
    foreground = s.foreground,
    background = s.background,
    cursor_bg = s.cursorColor,
    cursor_border = s.cursorColor,
    selection_bg = s.selectionBackground,
    ansi = { s.black, s.red, s.green, s.yellow, s.blue, s.purple, s.cyan, s.white },
    brights = {
      s.brightBlack, s.brightRed, s.brightGreen, s.brightYellow,
      s.brightBlue, s.brightPurple, s.brightCyan, s.brightWhite,
    },
  }
else
  wezterm.log_warn('No Windows Terminal scheme for theme ' .. theme .. '; using WezTerm defaults')
end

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
