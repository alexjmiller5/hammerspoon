local constants = require("constants")
local profileConstants = require("activeProfile").require("constants")
local helpers = require("helperFunctions")
local windows = require("windowManagement")

local M = {}

-- The active profile's Chromium browser (Chrome on personal, Island on work);
-- every Chromium build takes the same --new-window/--incognito switches.
local function browserExecutable()
  return helpers.appExecutable(profileConstants.appBundleIds.browser)
end

local function searchClipboard(mode)
  local script = helpers.requirePath(constants.paths.searchClipboard)
  if not script then return end
  local browser = helpers.requirePath(browserExecutable(), "executable")
  if not browser then return end
  local text = hs.pasteboard.getContents()
  if not text or text == "" then return end
  helpers.runTask(constants.paths.python, { script, "--mode", mode, "--browser", browser }, nil, text)
end

local actions = {
  -- App Launchers
  launchHerdr = function()
    hs.application.launchOrFocusByBundleID(constants.appBundleIds.herdr)
  end,
  launchGhostty = function()
    hs.application.launchOrFocusByBundleID(constants.appBundleIds.ghostty)
  end,
  launchVSCode = function()
    hs.application.launchOrFocusByBundleID(constants.appBundleIds.vscode)
  end,
  launchNotes = function()
    hs.application.launchOrFocusByBundleID(constants.appBundleIds.notes)
  end,
  launchBrowserNewWindow = function()
    helpers.runTask(browserExecutable(), { "--new-window" })
  end,
  launchZoom = function()
    hs.application.launchOrFocusByBundleID(constants.appBundleIds.zoom)
  end,
  launchSpotify = function()
    hs.application.launchOrFocusByBundleID(constants.appBundleIds.spotify)
  end,
  launchYouTube = function()
    hs.application.launchOrFocusByBundleID(profileConstants.appBundleIds.youtube)
  end,
  launchHammerspoon = function()
    hs.application.launchOrFocusByBundleID(constants.appBundleIds.hammerspoon)
  end,
  launchSystemSettings = function()
    hs.application.launchOrFocusByBundleID(constants.appBundleIds.systemSettings)
  end,
  launchXcode = function()
    hs.application.launchOrFocusByBundleID(constants.appBundleIds.xcode)
  end,
  launchFinder = function()
    hs.osascript.applescript(
      'tell application "Finder" \n if not (exists window 1) then make new Finder window \n activate \n end tell'
    )
  end,

  -- Scripts
  searchClipWindow = function()
    searchClipboard("window")
  end,
  searchClipIncognito = function()
    searchClipboard("incognito")
  end,
  openDesktopFolder = function()
    helpers.openFolder(profileConstants.paths.desktopFolder)
  end,
  openDocumentsFolder = function()
    helpers.openFolder(profileConstants.paths.documentsFolder)
  end,
  openApplicationsFolder = function()
    helpers.openFolder(profileConstants.paths.applicationsFolder)
  end,
  newIncognitoWindow = function()
    helpers.runTask(browserExecutable(), { "--incognito", "--new-window" })
  end,
  forceQuitApp = function()
    -- Native force-quit: SIGKILL (signal 9) the frontmost app directly via
    -- Hammerspoon — no shell/osascript needed. kill9() == `kill -9` (immediate,
    -- no cleanup), targeting exactly the app receiving input events.
    local app = hs.application.frontmostApplication()
    if app then app:kill9() end
  end,

  -- Window Management
  windowCenter = windows.center,
  windowCenterOrIrisSidebar = function()
    local origin = profileConstants.irisSidebarOrigin
    local app = hs.application.frontmostApplication()
    if not origin or not app or app:bundleID() ~= constants.appBundleIds.chrome then
      windows.center()
      return
    end
    local ok, url = hs.osascript.applescript(
      'tell application id "com.google.Chrome" to get URL of active tab of front window')
    local current = hs.application.frontmostApplication()
    if not current or current:pid() ~= app:pid() then return end
    local tabOrigin = ok and type(url) == "string" and url:match("^https://[^/%?#]+")
    if tabOrigin == origin then
      hs.eventtap.keyStroke({ "cmd" }, "/", 0, app)
    else
      windows.center()
    end
  end,
  windowLeft = function() windows.place("left") end,
  windowRight = function() windows.place("right") end,
  windowMaximize = function() windows.place("maximize") end,
  windowBottomHalf = function() windows.place("bottom") end,
  windowTopLeft = function() windows.place("topLeft") end,
  windowBottomLeft = function() windows.place("bottomLeft") end,
  windowTopRight = function() windows.place("topRight") end,
  windowBottomRight = function() windows.place("bottomRight") end,
  nextDesktop = function() windows.desktop("right") end,
  prevDesktop = function() windows.desktop("left") end,

  -- Native Hammerspoon
  reloadConfig = function()
    hs.reload()
  end,

  -- Control Spotify directly, regardless of which app has focus.
  spotifyNext = function() hs.spotify.next() end,
  spotifyPlayPause = function() hs.spotify.playpause() end,
  spotifyPrev = function() hs.spotify.previous() end,
}

-- Hotkey Definitions Table
M.definitions = {
  -- App Launchers
  { mods = { "alt" }, key = "h", action = actions.launchHerdr },
  {
    mods = { "alt" },
    key = "t",
    action = actions.launchGhostty
  },
  { mods = { "alt" }, key = "a", action = actions.launchNotes },
  { mods = { "alt" }, key = "b", action = actions.launchBrowserNewWindow },
  -- NOTE: alt+n / alt+shift+m / alt+shift+t deliberately have NO base
  -- bindings: the profiles own them. Profile bindings load after base ones and silently
  -- win any same-combo conflict, so a base binding here would be dead code.
  {
    mods = { "alt" },
    key = "v",
    action = actions.launchVSCode
  },
  {
    mods = { "alt" },
    key = "z",
    action = actions.launchZoom
  },
  {
    mods = { "alt" },
    key = "s",
    action = actions.launchSpotify
  },
  {
    mods = { "alt" },
    key = "y",
    action = actions.launchYouTube
  },
  {
    mods = { "alt", "shift" },
    key = "h",
    action = actions.launchHammerspoon
  },
  {
    mods = { "alt" },
    key = "x",
    action = actions.launchXcode
  },
  {
    mods = { "alt", "shift" },
    key = "s",
    action = actions.launchSystemSettings
  },
  {
    mods = { "alt" },
    key = "f",
    action = actions.launchFinder
  },
  -- Scripts
  {
    mods = { "alt", "shift" },
    key = "d",
    action = actions.openDesktopFolder
  },
  {
    mods = { "alt", "shift" },
    key = "e",
    action = actions.openDocumentsFolder
  },
  {
    mods = { "alt", "shift" },
    key = "a",
    action = actions.openApplicationsFolder
  },
  {
    mods = { "alt", "shift" },
    key = "b",
    action = actions.searchClipWindow
  },
  {
    mods = { "alt", "shift" },
    key = "i",
    action = actions.searchClipIncognito
  },
  {
    mods = { "alt" },
    key = "i",
    action = actions.newIncognitoWindow
  },
  {
    mods = { "cmd", "shift" },
    key = "q",
    action = actions.forceQuitApp
  },

  -- Window Management
  {
    mods = constants.hyperKeyMods,
    key = "/",
    action = actions.windowCenter
  },
  {
    mods = constants.hyperKeyMods,
    key = "left",
    action = actions.windowLeft
  },
  {
    mods = constants.hyperKeyMods,
    key = "right",
    action = actions.windowRight
  },
  {
    mods = constants.hyperKeyMods,
    key = "up",
    action = actions.windowMaximize
  },
  {
    mods = constants.hyperKeyMods,
    key = "down",
    action = actions.windowBottomHalf
  },
  {
    mods = constants.hyperKeyMods,
    key = "p",
    action = actions.windowTopLeft
  },
  {
    mods = constants.hyperKeyMods,
    key = ";",
    action = actions.windowBottomLeft
  },
  {
    mods = constants.hyperKeyMods,
    key = "[",
    action = actions.windowTopRight
  },
  {
    mods = constants.hyperKeyMods,
    key = "\'",
    action = actions.windowBottomRight
  },
  {
    mods = { "cmd", "shift" },
    key = "/",
    action = actions.windowCenterOrIrisSidebar
  },
  {
    mods = { "ctrl", "alt", "shift" },
    key = "right",
    action = actions.nextDesktop
  },
  {
    mods = { "ctrl", "alt", "shift" },
    key = "left",
    action = actions.prevDesktop
  },

  -- Hammerspoon Native
  {
    mods = constants.hyperKeyMods,
    key = "h",
    action = actions.reloadConfig
  },

  -- Media Remaps
  { mods = { "cmd" },                 key = "f9", action = actions.spotifyNext },
  { mods = { "cmd" },                 key = "f8", action = actions.spotifyPlayPause },
  { mods = { "cmd" },                 key = "f7", action = actions.spotifyPrev },

}

return M
