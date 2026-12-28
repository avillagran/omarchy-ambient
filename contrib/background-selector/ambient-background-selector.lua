-- Open the Ambient Background and Theme selectors (direct Quickshell IPC with CLI fallback).
local bg_cmd = 'omarchy-shell avillagran.ambient-selector toggleBackgrounds >/dev/null 2>&1 || "$HOME/.local/bin/omarchy-ambient-select" backgrounds || omarchy-ambient-select backgrounds'
local theme_cmd = 'omarchy-shell avillagran.ambient-selector toggleThemes >/dev/null 2>&1 || "$HOME/.local/bin/omarchy-ambient-select" themes || omarchy-ambient-select themes'

hl.unbind("SUPER + CTRL + SPACE")
o.bind("SUPER + CTRL + SPACE", "Background selector", bg_cmd)

hl.unbind("SUPER + CTRL + W")
o.bind("SUPER + CTRL + W", "Background selector", bg_cmd)

hl.unbind("SUPER + SHIFT + CTRL + SPACE")
o.bind("SUPER + SHIFT + CTRL + SPACE", "Theme selector", theme_cmd)

hl.unbind("SUPER + CTRL + T")
o.bind("SUPER + CTRL + T", "Theme selector", theme_cmd)

-- Keep Ambient's video layer instant on boot/theme handoffs, matching OWE's rule.
hl.layer_rule({ match = { namespace = "^omarchy-ambient-video$" }, no_anim = true, animation = "none" })

-- Ambient's reversible shims are in ~/.local/bin, which a session may list after
-- /usr/bin. The one for `owe` goes just before /usr/bin, behind Omarchy's account
-- dispatchers and mise; the shutdown outro's has to come before $OMARCHY_PATH/bin.
do
  local home = os.getenv("HOME") or ""
  if home ~= "" then
    local shim_dir = home .. "/.local/bin"
    local shim = io.open(shim_dir .. "/owe", "r")
    local outro_enabled = false
    local outro_f = io.open(home .. "/.config/omarchy/ambient/outro.conf", "r")
    if outro_f then
      local txt = outro_f:read("*a") or ""
      outro_f:close()
      if txt:match("enabled=yes") then outro_enabled = true end
    end
    if shim or outro_enabled then
      if shim then shim:close() end
      local cur = os.getenv("PATH") or "/usr/local/bin:/usr/bin"
      local kept, pos = {}, nil
      for entry in cur:gmatch("[^:]+") do
        if entry ~= shim_dir then
          table.insert(kept, entry)
          if entry == "/usr/bin" then pos = pos or #kept end
        end
      end
      if outro_enabled then pos = 1 end
      table.insert(kept, pos or 1, shim_dir)
      hl.env("PATH", table.concat(kept, ":"))
    end
  end
end
