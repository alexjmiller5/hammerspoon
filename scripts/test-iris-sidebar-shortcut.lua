-- Exercise personal browser dispatch through the same shared helpers as Verdict.
local root = arg[1] or "."
local chrome, island, iris = "com.google.Chrome", "io.island.Island", "test.iris.desktop"
local origin = "https://iris.example"
local calls, front, irisResult = {}, chrome, true
local menu, stroke
local env = setmetatable({hs = {
  logger = {new = function() return {} end},
  application = {frontmostApplication = function()
    return {bundleID = function() return front end, selectMenuItem = function(_, path) menu = path end}
  end},
  eventtap = {keyStroke = function(mods, key) stroke = table.concat(mods, "+") .. "+" .. key end},
  osascript = {applescript = function(script)
    calls[#calls + 1] = script
    return true, script:find(origin, 1, true) and irisResult or false
  end},
}}, {__index = _G})
local helpers, centered
local hyper = {"cmd", "shift", "alt", "ctrl"}
env.require = function(name)
  if name == "profiles.personal.constants" then return {irisSidebarOrigin = origin, appBundleIds = {iris = iris}} end
  if name == "constants" then return {appBundleIds = {chrome = chrome, island = island}, hyperKeyMods = hyper} end
  if name == "activeProfile" then return {require = function() return {appBundleIds = {}, paths = {}} end} end
  if name == "helperFunctions" then return helpers end
  if name == "windowManagement" then return {center = function() centered = true end} end
  if name == "hyperKey" then return {} end
  error(name)
end
helpers = assert(loadfile(root .. "/helperFunctions.lua", "t", env))()
local definitions = assert(loadfile(root .. "/profiles/personal/appBasedHotkeys.lua", "t", env))().definitions
local dispatch
for _, def in ipairs(definitions) do
  if def.key == "\\" and table.concat(def.mods, "+") == "cmd+shift" then
    assert(not dispatch, "duplicate browser sidebar shortcut")
    dispatch = def.action
  end
end
assert(dispatch, "missing browser shortcut")
dispatch()
assert(#calls == 1 and calls[1]:find("location.origin", 1, true) and calls[1]:find("Backslash", 1, true),
  "Iris should receive a scoped Cmd+backslash without invoking the browser sidebar")
calls, irisResult = {}, false
dispatch()
assert(#calls == 2 and calls[2]:find("vd-review", 1, true), "Verdict still handles its own pages")
calls, front = {}, island
dispatch()
assert(#calls == 1 and calls[1]:find("vd-review", 1, true), "Island keeps its Verdict behavior")
local duplicate
for _, def in ipairs(definitions) do
  if def.key == "d" and table.concat(def.mods, "+") == "cmd+shift" then
    for _, bundle in ipairs(def.only or {}) do
      if bundle == chrome then duplicate = def.action end
    end
  end
end
assert(duplicate, "missing Iris duplicate shortcut")
calls, front, irisResult = {}, chrome, true
duplicate()
assert(#calls == 1 and calls[1]:find("location.origin", 1, true) and calls[1]:find("KeyD", 1, true) and not menu,
  "Iris web should receive a scoped Cmd+D")
calls, irisResult = {}, false
duplicate()
assert(#calls == 1 and menu and menu[1] == "Bookmarks" and menu[2] == "Bookmark All Tabs…",
  "Chrome preserves Bookmark All Tabs outside Iris")
calls, front = {}, iris
duplicate()
assert(#calls == 0 and stroke == "cmd+d", "Native Iris should receive Cmd+D directly")
local globals = assert(loadfile(root .. "/globalHotkeys.lua", "t", env))().definitions
for _,def in ipairs(globals) do
  if def.key == "/" and table.concat(def.mods, "+") == "cmd+shift" then
    calls, front = {}, chrome
    def.action()
    assert(centered and #calls == 0, "Cmd+Shift+slash remains window centering")
  end
end
print("Iris sidebar, row duplication, Verdict and window centering shortcut dispatch passed")
