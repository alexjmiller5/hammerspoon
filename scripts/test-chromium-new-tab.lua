-- Run through hs -c; real dispatch, no browser mutations or posted keys.
local helpers = require("helperFunctions")
local realFront, realScript = hs.application.frontmostApplication, hs.osascript.applescript
local realMenu, realError = helpers.tryMenuItem, helpers.reportError
local available, selected, reads, alert, appID, tabTitle, windowTitle, readOK, hasWindow
local window = { id = function() return 7 end, title = function() return windowTitle end }
local app = { bundleID = function() return appID end,
  focusedWindow = function() return hasWindow and window or nil end }
local ok, err = pcall(function()
  hs.application.frontmostApplication = function() return app end
  hs.osascript.applescript = function()
    reads = reads + 1
    return readOK, tabTitle
  end
  helpers.tryMenuItem = function(path)
    local name = table.concat(path, "/")
    if available[name] then selected[#selected+1] = name; return true end
    return false
  end
  helpers.reportError = function(message) alert = message end
  for _, id in ipairs({ "com.google.Chrome", "io.island.Island" }) do
    appID = id
    for _, case in ipairs({
      { title = "Page - Part of Research - Google Chrome", want = "Tab/New Tab Below" },
      { title = "Page - Part of Research - Google Chrome", horizontal = true, want = "Tab/New Tab to the Right" },
      { title = "Page - Google Chrome", want = "File/New Tab" },
      { title = "Page - Part of Research - Google Chrome", failRead = true, want = "File/New Tab" },
      { title = "Page - Part of Research - Google Chrome", missing = true, want = "File/New Tab" },
      { noWindow = true, want = "File/New Tab" },
      -- Page titles cannot impersonate the browser's native group indicator.
      { page = "Page - Part of Fake group", title = "Page - Part of Fake group - Google Chrome", want = "File/New Tab" },
    }) do
      selected, reads, alert = {}, 0, nil
      tabTitle, windowTitle = case.page or "Page", case.title
      readOK, hasWindow = not case.failRead, not case.noWindow
      available = { ["File/New Tab"] = true }
      if not case.missing then available[case.horizontal and "Tab/New Tab to the Right" or "Tab/New Tab Below"] = true end
      helpers.newChromiumTab()
      assert(#selected == 1 and selected[1] == case.want, tostring(case.want).." got "..table.concat(selected,","))
      assert(reads <= 1, "one active-tab read, never tab enumeration")
    end
  end
  appID, selected = "fixture.other", {}
  helpers.newChromiumTab()
  assert(#selected == 0, "other apps are untouched")
  local found = false
  for _, d in ipairs(require("appBasedHotkeys").definitions) do
    if d.key == "t" and table.concat(d.mods, "+") == "cmd" and d.only
      and d.only[1] == "com.google.Chrome" then
      found = true
      assert(d.action == helpers.newChromiumTab, "shared direct dispatch")
      assert(d.only[2] == "io.island.Island", "both browser identities")
    end
  end
  assert(found, "both profiles need the shared Chromium Cmd+T definition")
end)
hs.application.frontmostApplication, hs.osascript.applescript = realFront, realScript
helpers.tryMenuItem, helpers.reportError = realMenu, realError
assert(ok, err)
return "ok"
