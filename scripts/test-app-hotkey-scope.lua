-- Run through hs -c; no real bindings or application activation.
local helpers = require("helperFunctions")
local watchers = require("watcherFunctions")
local realFront, realNew = hs.application.frontmostApplication, hs.application.watcher.new
local function app(id) return { bundleID = function() return id end } end
local function key()
  return { enabled = false, enable = function(self) self.enabled = true end,
    disable = function(self) self.enabled = false end }
end
local herdr, chrome = key(), key()
local registry = {
  ["dev.herdr.app"] = { only = { herdr }, except = {} },
  ["com.google.Chrome"] = { only = { chrome }, except = {} },
}
local callback
local ok, err = pcall(function()
  hs.application.frontmostApplication = function() return app("dev.herdr.app") end
  hs.application.watcher.new = function(fn) callback = fn; return {} end
  -- Reproduce the old init's enable before constructing the watcher.
  helpers.updateActiveAppHotkeys(app("dev.herdr.app"), registry, nil)
  watchers.createAppBasedHotkeyWatcher(registry)
  callback("Chrome", hs.application.watcher.activated, app("com.google.Chrome"))
  assert(not herdr.enabled, "Herdr Cmd+T must disable on first transition after reload")
  assert(chrome.enabled, "Chrome bindings enabled")
  callback("Finder", hs.application.watcher.activated, app("com.apple.finder"))
  assert(not chrome.enabled and not herdr.enabled, "other apps retain native shortcuts")
  herdr.enabled, chrome.enabled = false, false
  watchers.createAppBasedHotkeyWatcher(registry)
  assert(herdr.enabled, "watcher initializes current app and owns its previous ID")
end)
hs.application.frontmostApplication, hs.application.watcher.new = realFront, realNew
assert(ok, err)
return "ok"
