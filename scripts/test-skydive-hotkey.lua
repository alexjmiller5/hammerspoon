-- Run: hs -c 'print(pcall(dofile, hs.configdir .. "/scripts/test-skydive-hotkey.lua"))'
-- Hyper+Space must press the chord Skydive is configured with, and nothing else.
local strokes = {}
local hyper = { "cmd", "alt", "ctrl", "shift" }
local env = setmetatable({ hs = {
  logger = { new = function() return {} end },
  eventtap = { keyStroke = function(mods, key, delay, app)
    strokes[#strokes + 1] = { mods = table.concat(mods, "+"), key = key, delay = delay, app = app }
  end },
} }, { __index = _G })
local cache = {
  constants = { hyperKeyMods = hyper, appBundleIds = {} },
  helperFunctions = {},
  ["profiles.personal.constants"] = { appBundleIds = {}, paths = {} },
  ["profiles.personal.otp"] = {},
  ["profiles.personal.otpMail"] = {},
  ["profiles.personal.tailscale"] = {},
}
env.require = function(name) return assert(cache[name], "unexpected require " .. name) end
local definitions = assert(loadfile(hs.configdir .. "/profiles/personal/globalHotkeys.lua", "t", env))().definitions
local found
for _, def in ipairs(definitions) do
  if def.mods == hyper and def.key == "space" then
    assert(not found, "Hyper+Space must be bound once")
    found = def
  end
end
assert(found, "Hyper+Space must be bound through the shared Hyper mods object")
found.action()
assert(#strokes == 1, "one launcher keystroke per press")
assert(strokes[1].mods == "cmd+alt+ctrl+shift" and strokes[1].key == "space",
  "must press the four-modifier Space chord the launcher is registered on")
assert(strokes[1].delay == 0 and strokes[1].app == nil, "the chord is a global hotkey: post it system-wide, undelayed")
print("skydive-hotkey: all checks passed")
