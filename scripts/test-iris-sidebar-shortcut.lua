-- Test the actual global binding with fake front apps and Chrome tab URLs.
local root = arg[1] or "."
local calls, front, url, automationOK, race = {}, nil, nil, true, false
local chrome = { bundleID = function() return "com.google.Chrome" end, pid = function() return 12 end }
local other = { bundleID = function() return "org.example.editor" end, pid = function() return 13 end }
local origin = "https://iris.example"
local profile = { irisSidebarOrigin = origin, appBundleIds = { browser = "com.google.Chrome" }, paths = {} }
local hyper = { "cmd", "shift", "alt", "ctrl" }
local env = setmetatable({ hs = {
  application = { frontmostApplication = function() return front end },
  osascript = { applescript = function(script)
    assert(script:find('tell application id "com.google.Chrome"', 1, true))
    calls.read = true
    if race then front = other end
    return automationOK, url
  end },
  eventtap = { keyStroke = function(modifiers, key, delay, target)
    assert(#modifiers == 1 and modifiers[1] == "cmd" and key == "/" and delay == 0 and target == chrome)
    calls.remap = true
  end },
}, require = function(name)
  if name == "constants" then return { hyperKeyMods = hyper, appBundleIds = { chrome = "com.google.Chrome" }, paths = {} } end
  if name == "activeProfile" then return { require = function() return profile end } end
  if name == "helperFunctions" then return {} end
  if name == "windowManagement" then return { center = function() calls.center = true end } end
  error(name)
end }, { __index = _G })
local keys = assert(loadfile(root .. "/globalHotkeys.lua", "t", env))().definitions
local dispatch, hyperCenter
for _, def in ipairs(keys) do
  if def.key == "/" and table.concat(def.mods, "+") == "cmd+shift" then dispatch = def.action end
  if def.key == "/" and def.mods == hyper then hyperCenter = def.action end
end
front, url = chrome, origin .. "/workspace/?x=1"
dispatch()
assert(calls.remap and not calls.center, "Cmd+Shift+/ must send Cmd+/ on the configured Iris origin")
for _, invalid in ipairs({origin .. ".example/workspace", "http://iris.example/", "https://other.example/?next=" .. origin}) do
  calls, url = {}, invalid
  dispatch()
  assert(calls.read and calls.center and not calls.remap, "other origins retain window centering")
end
calls, front = {}, other
dispatch()
assert(not calls.read and calls.center and not calls.remap)
calls, front, url = {}, chrome, origin .. "/workspace/"
hyperCenter()
assert(calls.center and not calls.read)
calls, automationOK = {}, false
dispatch()
assert(calls.read and calls.center and not calls.remap)
calls, automationOK, race = {}, true, true
dispatch()
assert(calls.read and not calls.remap and not calls.center, "changing front app during lookup must not send a shortcut")
print("Iris origin remap and window centering fallback passed")
