local log              = hs.logger.new("Profile App Based Hotkeys", "debug")

local profileConstants = require("profiles.personal.constants")
local helperFunctions  = require("helperFunctions")
local constants        = require("constants")

local M                = {}

local actions          = {
  toggleSiteSidebar = function()
    local app = hs.application.frontmostApplication()
    local id = app and app:bundleID()
    if id == constants.appBundleIds.chrome
        and helperFunctions.sendIrisShortcut(id, profileConstants.irisSidebarOrigin, "\\", "Backslash") then return end
    if id == constants.appBundleIds.chrome or id == constants.appBundleIds.island then
      helperFunctions.toggleVerdictSidebar(id)
    end
  end,
  duplicateIrisRow = function()
    local app = hs.application.frontmostApplication()
    if not app then return end
    local id = app:bundleID()
    if id == profileConstants.appBundleIds.iris then
      hs.eventtap.keyStroke({"cmd"}, "d", 0, app)
    elseif id == constants.appBundleIds.chrome
        and not helperFunctions.sendIrisShortcut(id, profileConstants.irisSidebarOrigin, "d", "KeyD") then
      app:selectMenuItem({"Bookmarks", "Bookmark All Tabs…"})
    end
  end,
  -- PWA
  pwaDevTools = function()
    hs.eventtap.keyStroke({ "cmd", "alt" }, "i")
  end,

  sendUrlToReceptor = function()
    local ok, url = hs.osascript.applescript(
      'tell application id "com.google.Chrome" to get URL of active tab of front window')
    if not ok or type(url) ~= "string" or url == "" then
      helperFunctions.reportError("Could not read the current Chrome tab URL")
      return
    end
    -- receptor://recept deep link (Receptor.app handles it without a window);
    -- -g keeps Chrome focused. The source shows on the Synapse execution.
    helperFunctions.runTask("/usr/bin/open", { "-g", helperFunctions.receptorURL(url, "hammerspoon-chrome-url") },
      function(code) if code == 0 then hs.alert.show("Queued in Receptor") end end)
  end,

  -- iMessage
  markReadUnread = function()
    if not helperFunctions.tryMenuItem({ "Conversation", "Mark as Read" }) then
      helperFunctions.tryMenuItem({ "Conversation", "Mark as Unread" })
    end
  end,

  -- Texts
  textsPrevChat = function() hs.eventtap.keyStroke({ "cmd", "shift" }, "[") end,
  textsNextChat = function() hs.eventtap.keyStroke({ "cmd", "shift" }, "]") end,

  -- T3 Chat
  t3ToggleSidebar = function() hs.eventtap.keyStroke({ "cmd" }, "b") end,

  -- 1Password
  hitCommandF = function()
    hs.eventtap.keyStroke({ "cmd" }, "f")
  end,

  -- 1Password + Photos share the same View-menu sidebar toggle
  toggleSidebarViaMenu = function()
    if not helperFunctions.tryMenuItem({ "View", "Show Sidebar" }) then
      helperFunctions.tryMenuItem({ "View", "Hide Sidebar" })
    end
  end,
}

-- App bundle-ID lists for `only`/`except`, defined once and shared so a repeated
-- app (such as Messages or 1Password) isn't
-- spelled out on every definition. These lists are only read, never mutated.
local apps = {
  googleMaps  = { profileConstants.appBundleIds.googleMaps },
  chrome      = { constants.appBundleIds.chrome },
  t3Chat      = { profileConstants.appBundleIds.t3Chat },
  messages    = { profileConstants.appBundleIds.messages },
  texts       = { profileConstants.appBundleIds.texts },
  onePassword = { profileConstants.appBundleIds.onePassword },
  photos      = { profileConstants.appBundleIds.photos },
}

M.definitions          = {
  { mods = { "cmd", "shift" }, key = "\\", action = actions.toggleSiteSidebar,
    only = { constants.appBundleIds.chrome, constants.appBundleIds.island } },
  { mods = { "cmd", "shift" }, key = "d", action = actions.duplicateIrisRow,
    only = { constants.appBundleIds.chrome, profileConstants.appBundleIds.iris } },
  -- Google Maps PWA
  {
    mods = { "cmd", "shift" },
    key = "d",
    action = actions.pwaDevTools,
    only = apps.googleMaps
  },

  -- Chrome
  {
    mods = { "cmd", "shift" },
    key = "s",
    action = actions.sendUrlToReceptor,
    only = apps.chrome
  },

  -- T3 Chat
  {
    mods = { "cmd" },
    key = "\\",
    action = actions.t3ToggleSidebar,
    only = apps.t3Chat
  },

  -- Messages
  {
    mods = { "cmd" },
    key = "u",
    action = actions.markReadUnread,
    only = apps.messages
  },

  -- Texts
  {
    mods = {},
    key = "up",
    action = actions.textsPrevChat,
    only = apps.texts
  },
  {
    mods = {},
    key = "down",
    action = actions.textsNextChat,
    only = apps.texts
  },

  -- 1Password
  {
    mods = { "cmd" },
    key = "k",
    action = actions.hitCommandF,
    only = apps.onePassword
  },
  {
    mods = { "cmd" },
    key = "\\",
    action = actions.toggleSidebarViaMenu,
    only = apps.onePassword
  },

  -- Photos
  {
    mods = { "cmd" },
    key = "\\",
    action = actions.toggleSidebarViaMenu,
    only = apps.photos
  },
}

return M
