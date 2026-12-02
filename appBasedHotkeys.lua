local log = hs.logger.new("App Based Hotkeys", "debug")

local constants = require("constants")
local helperFunctions = require("helperFunctions")
local windows = require("windowManagement")
local connection = require("herdrConnection")

local M = {}

local nativeBin = "/etc/profiles/per-user/" .. os.getenv("USER") .. "/bin/"
local function nativeTask(name, args, message)
  return helperFunctions.runTask(nativeBin .. name, args, function(code, _, err)
    if code ~= 0 then helperFunctions.reportError(err ~= "" and err or message) end
    return true
  end)
end

local function fastHerdr(command, fallback, args, message)
  return helperFunctions.runTask(nativeBin .. "herdr-app", { "do", "compact-terminals-bar." .. command }, function(code)
    -- Other layouts retain the existing cross-space navigation and undo helper.
    if code ~= 0 then nativeTask(fallback, args, message) end
    return true
  end)
end

local actions = {
  herdrNewSession = function()
    connection.run("new", function() nativeTask("herdr-app", { "do", "tab.new" }, "Could not open a tab") end)
  end,
  herdrSplitRight = function()
    connection.run("split-right", function() nativeTask("herdr-app", { "do", "pane.split", "--direction", "right" }, "Could not split the pane") end)
  end,
  herdrSplitDown = function()
    connection.run("split-down", function() nativeTask("herdr-app", { "do", "pane.split", "--direction", "down" }, "Could not split the pane") end)
  end,
  herdrCloseSession = function()
    -- Native close already captures, saves and revalidates the exact sessions.
    fastHerdr("close", "herdr-native", { "close" }, "Could not save the session; tab left open")
  end,
  herdrReopenSession = function()
    connection.run("reopen", function()
      nativeTask("herdr-native", { "reopen" }, "Could not resume the saved session")
    end)
  end,
  herdrNextPane = function()
    connection.run("pane-next", function()
      nativeTask("herdr-native", { "pane-next" }, "Could not select the next pane")
    end)
  end,
  herdrPreviousPane = function()
    connection.run("pane-previous", function()
      nativeTask("herdr-native", { "pane-previous" }, "Could not select the previous pane")
    end)
  end,
  herdrReconnect = function()
    nativeTask("herdr-native", { "reconnect" }, "Could not reconnect the selected machine")
  end,
  herdrNextSession = function()
    fastHerdr("next", "herdr-navigate", { "next" }, "Could not select the next session")
  end,
  herdrPreviousSession = function()
    fastHerdr("previous", "herdr-navigate", { "previous" }, "Could not select the previous session")
  end,
  windowMakeLarger = function() windows.resize(0.05) end,
  windowMakeSmaller = function() windows.resize(-0.05) end,
  contactsEdit = function()
    if not helperFunctions.tryMenuItem({ "Edit", "Edit Card" }) then
      helperFunctions.reportError("Select an editable contact in Contacts first.")
    end
  end,
  claudeToggleSidebar = function()
    hs.eventtap.keyStroke({ "cmd" }, ".")
  end,
  xcodeToggleSidebar = function()
    if not helperFunctions.tryMenuItem({ "View", "Navigators", "Show Navigator" }) then
      helperFunctions.tryMenuItem({ "View", "Navigators", "Hide Navigator" })
    end
  end,
  zoomToggleMute = function() hs.eventtap.keyStroke({ "cmd", "shift" }, "a") end,
  spotifyToggleSidebars = function()
    hs.eventtap.keyStroke({ "alt", "shift" }, "l")
    hs.eventtap.keyStroke({ "alt", "shift" }, "r")
  end,
  -- Chromium browsers (Chrome, Island) share these menus and AX tree.
  chromeDuplicateTab = function()
    helperFunctions.tryMenuItem({ "Tab", "Duplicate Tab" })
    helperFunctions.tryMenuItem({ "Tab", "Select Previous Tab" })
  end,
  chromeDuplicateAndGoBack = function()
    helperFunctions.tryMenuItem({ "Tab", "Duplicate Tab" })
    helperFunctions.tryMenuItem({ "History", "Back" })
  end,
  chromeToggleDevTools = function()
    helperFunctions.tryMenuItem({ "View", "Developer", "Developer Tools" })
  end,
  chromeToggleSidebar = helperFunctions.toggleVerticalTabs,

  previewToggleSidebar = function()
    if PreviewSidebarVisible then
      helperFunctions.tryMenuItem({ "View", "Hide Sidebar" })
      PreviewSidebarVisible = false
    else
      helperFunctions.tryMenuItem({ "View", "Thumbnails" })
      PreviewSidebarVisible = true
    end
  end,

  -- Hammerspoon Native
  hammerspoonReload = function()
    hs.reload()
  end,

  -- Generic
  quit = function()
    hs.eventtap.keyStroke({ "cmd" }, "q")
  end,
}

-- App bundle-ID lists for `only`/`except`, defined once and shared so a repeated
-- app (e.g. the Chromium browsers, used 4×) isn't spelled out on every definition. These lists
-- are only read (never mutated), so sharing one table across definitions is safe.
local apps = {
  herdr      = { constants.appBundleIds.herdr },
  finder      = { constants.appBundleIds.finder },
  contacts    = { constants.appBundleIds.contacts },
  claude      = { constants.appBundleIds.claude },
  xcode       = { constants.appBundleIds.xcode },
  zoom        = { constants.appBundleIds.zoom },
  spotify     = { constants.appBundleIds.spotify },
  chromium    = { constants.appBundleIds.chrome, constants.appBundleIds.island },
  hammerspoon = { constants.appBundleIds.hammerspoon },
  notes       = { constants.appBundleIds.notes },
  preview     = { constants.appBundleIds.preview },
}

M.definitions = {
  { mods = { "cmd" }, key = "t", action = actions.herdrNewSession, only = apps.herdr },
  { mods = { "cmd" }, key = "d", action = actions.herdrSplitRight, only = apps.herdr },
  { mods = { "cmd", "shift" }, key = "d", action = actions.herdrSplitDown, only = apps.herdr },
  { mods = { "cmd" }, key = "]", action = actions.herdrNextPane, only = apps.herdr },
  { mods = { "cmd" }, key = "[", action = actions.herdrPreviousPane, only = apps.herdr },
  { mods = { "cmd", "shift" }, key = "r", action = actions.herdrReconnect, only = apps.herdr },
  { mods = { "cmd" }, key = "w", action = actions.herdrCloseSession,
    only = apps.herdr },
  { mods = { "cmd", "shift" }, key = "t", action = actions.herdrReopenSession,
    only = apps.herdr },
  -- Traverse every open tab across machines/spaces, independent of layout.
  { mods = { "cmd", "shift" }, key = "]", action = actions.herdrNextSession,
    only = apps.herdr },
  { mods = { "cmd", "shift" }, key = "[", action = actions.herdrPreviousSession,
    only = apps.herdr },
  -- Finder owns Cmd+Plus/Minus for icon sizing (Plus is Shift+Equals on U.S.).
  { mods = { "cmd", "shift" }, key = "=", action = actions.windowMakeLarger,
    except = apps.finder },
  { mods = { "cmd", "shift" }, key = "-", action = actions.windowMakeSmaller,
    except = apps.finder },

  -- Contacts retains its native Cmd+S save action.
  { mods = { "cmd" }, key = "e", action = actions.contactsEdit,
    only = apps.contacts },

  -- Claude
  { mods = { "cmd" }, key = "\\", action = actions.claudeToggleSidebar,
    only = apps.claude },

  -- Xcode
  { mods = { "cmd" }, key = "\\", action = actions.xcodeToggleSidebar,
    only = apps.xcode },

  -- Zoom
  { mods = { "cmd" }, key = "u", action = actions.zoomToggleMute,
    only = apps.zoom },

  -- Spotify
  { mods = { "cmd" }, key = "\\", action = actions.spotifyToggleSidebars,
    only = apps.spotify },

  -- Chromium browsers
  { mods = { "cmd" }, key = "t", action = helperFunctions.newChromiumTab,
    only = apps.chromium },
  { mods = { "cmd" },                 key = "\\", action = actions.chromeToggleSidebar,
    only = apps.chromium },
  { mods = { "cmd" },                 key = "d", action = actions.chromeDuplicateTab,
    only = apps.chromium },
  { mods = { "cmd", "alt", "shift" }, key = "[", action = actions.chromeDuplicateAndGoBack,
    only = apps.chromium },
  { mods = { "cmd", "shift" },        key = "d", action = actions.chromeToggleDevTools,
    only = apps.chromium },

  -- Hammerspoon
  { mods = { "cmd" }, key = "r", action = actions.hammerspoonReload,
    only = apps.hammerspoon },

  -- Notes
  { mods = { "cmd" }, key = "w", action = actions.quit,
    only = apps.notes },

  -- Preview
  { mods = { "cmd" }, key = "\\", action = actions.previewToggleSidebar,
    only = apps.preview },
}

return M
