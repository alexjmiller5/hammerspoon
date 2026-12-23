local log = hs.logger.new("Profile Global Hotkeys", "debug")

local profileConstants = require("profiles.personal.constants")
local constants = require("constants")
local helpers = require("helperFunctions")
local otp = require("profiles.personal.otp")
local otpMail = require("profiles.personal.otpMail")
local tailscale = require("profiles.personal.tailscale")

local M = {}

local actions = {
  focusChrome = function()
    local space = hs.spaces.focusedSpace()
    if not space then
      helpers.reportError("Could not determine the current Space")
      return
    end
    local app = hs.application.get(constants.appBundleIds.chrome)
    local existing = {}
    for _, win in ipairs(app and app:allWindows() or {}) do
      existing[win:id()] = true
      if win:isStandard() and not win:isMinimized() then
        for _, windowSpace in ipairs(hs.spaces.windowSpaces(win:id()) or {}) do
          if windowSpace == space then win:focus(); return end
        end
      end
    end
    local ok = hs.osascript.applescript(
      'tell application id "com.google.Chrome" to make new window')
    if not ok then helpers.reportError("Could not create a Chrome window"); return end
    -- Chrome's script window IDs differ from native window IDs. Wait for the
    -- new native window, then enforce the requested Space before focusing it.
    local function focusCreated(attempt)
      local chrome = hs.application.get(constants.appBundleIds.chrome)
      for _, win in ipairs(chrome and chrome:allWindows() or {}) do
        if not existing[win:id()] and win:isStandard() then
          local onSpace = false
          for _, id in ipairs(hs.spaces.windowSpaces(win:id()) or {}) do
            if id == space then onSpace = true end
          end
          if not onSpace and not hs.spaces.moveWindowToSpace(win, space) then
            helpers.reportError("Could not move the new Chrome window to this Space")
            return
          end
          win:focus()
          return
        end
      end
      if attempt < 10 then
        hs.timer.doAfter(0.1, function() focusCreated(attempt + 1) end)
      else
        helpers.reportError("Chrome's new window is not available yet")
      end
    end
    focusCreated(1)
  end,

  -- App Launchers
  launchGoogleMaps = function() hs.application.launchOrFocusByBundleID(profileConstants.appBundleIds.googleMaps) end,
  launchLegcord = function() hs.application.launchOrFocusByBundleID(profileConstants.appBundleIds.legcord) end,
  launchMail = function() hs.application.launchOrFocusByBundleID(profileConstants.appBundleIds.mail) end,
  launchMessages = function() hs.application.launchOrFocusByBundleID(profileConstants.appBundleIds.messages) end,
  launchIris = function() hs.application.launchOrFocusByBundleID(profileConstants.appBundleIds.iris) end,
  launchNotionCalendar = function() hs.application.launchOrFocusByBundleID(profileConstants.appBundleIds.notionCalendar) end,
  launchPhotos = function() hs.application.launchOrFocusByBundleID(profileConstants.appBundleIds.photos) end,
  launchWhatsApp = function() hs.application.launchOrFocusByBundleID(profileConstants.appBundleIds.whatsapp) end,
  launchOnePassword = function() hs.application.launchOrFocusByBundleID(profileConstants.appBundleIds.onePassword) end,
  launchTelegram = function() hs.application.launchOrFocusByBundleID(profileConstants.appBundleIds.telegram) end,

  -- Raycast Extensions
  openClipboardHistory = function()
    hs.urlevent.openURL("raycast://extensions/raycast/clipboard-history/clipboard-history")
  end,
  searchEmojisAndSymbols = function()
    hs.urlevent.openURL("raycast://extensions/raycast/emoji-symbols/search-emoji-symbols")
  end,
  searchFiles = function() hs.urlevent.openURL("raycast://extensions/raycast/file-search/search-files") end,
  openDownloadsFolder = function() helpers.openFolder(profileConstants.paths.downloadsFolder) end,
  -- Handy (local speech to text): first press starts recording, second press stops and pastes
  dictate = function() helpers.runTask("/Applications/Handy.app/Contents/MacOS/handy", { "--toggle-transcription" }) end,
  -- Types the latest incoming 2FA code from Messages + Return (see otp.lua)
  pasteLatestOtp = otp.pasteLatest,
  -- Same, from Gmail via gog (Touch ID for 1Password) (see otpMail.lua)
  pasteLatestMailOtp = otpMail.pasteLatest,

  -- Shortcuts
  -- Capture Song chooses Apple recognition or offline Cochlea recording.
  captureSongWithCochlea = function() helpers.runTask("/usr/bin/shortcuts", { "run", "1141289A-7BBF-4270-8FBB-3F2B81F6CD1C" }) end,
  -- Receptor's capture panel; source names the hotkey, logged on the Synapse execution
  receptor = function(key)
    return function()
      helpers.runTask("/usr/bin/open", { "-g", "receptor://compose?source=hammerspoon-hyper-" .. key })
    end
  end,

  toggleTailscale = tailscale.toggle,

  -- ChatGPT's Skydive launcher has no URL scheme and cannot register Hyper (a
  -- Hammerspoon modal), so Hyper+Space presses the real four-modifier chord
  -- its launcher shortcut is set to (nix-config's macos-skydive-launcher).
  openSkydive = function() hs.eventtap.keyStroke(constants.hyperKeyMods, "space", 0) end,

  -- Verdict review pages toggle comment mode on Ctrl+Option+C (its verdict.js);
  -- a page cannot see Hyper itself, so Hyper+C sends that combo to Chrome.
  toggleVerdictComments = function()
    local app = hs.application.frontmostApplication()
    if app and app:bundleID() == constants.appBundleIds.chrome then
      hs.eventtap.keyStroke({ "ctrl", "alt" }, "c", 0, app)
    end
  end,
}

-- Hotkey Definitions Table
M.definitions = {
  -- App Launchers
  { mods = constants.hyperKeyMods,    key = "b",  action = actions.focusChrome },
  { mods = { "alt" },                 key = "d",  action = actions.launchLegcord },
  { mods = { "alt" },                 key = "m",  action = actions.launchMail },
  { mods = { "alt" },                 key = "n",  action = actions.launchIris },
  { mods = { "alt" },                 key = "c",  action = actions.launchNotionCalendar },
  { mods = { "alt" },                 key = "p",  action = actions.launchPhotos },
  { mods = { "alt" },                 key = "w",  action = actions.launchWhatsApp },
  { mods = { "alt" },                 key = "1",  action = actions.launchOnePassword },
  { mods = { "alt", "shift" },        key = "g",  action = actions.launchGoogleMaps },
  { mods = { "alt", "shift" },        key = "m",  action = actions.launchMessages },
  { mods = { "alt", "shift" },        key = "t",  action = actions.launchTelegram },
  -- Raycast Extensions
  { mods = { "cmd", "shift" },        key = "h",  action = actions.openClipboardHistory },
  { mods = { "cmd", "shift" },        key = "e",  action = actions.searchEmojisAndSymbols },
  { mods = { "cmd", "shift" },        key = "f",  action = actions.searchFiles },
  { mods = { "alt", "shift" },        key = "w",  action = actions.openDownloadsFolder },
  { mods = constants.hyperKeyMods,    key = "d",  action = actions.dictate },
  { mods = constants.hyperKeyMods,    key = "t",  action = actions.toggleTailscale },
  { mods = constants.hyperKeyMods,    key = "c",  action = actions.toggleVerdictComments },
  { mods = constants.hyperKeyMods,    key = "space", action = actions.openSkydive },
  { mods = { "cmd", "shift" },        key = "o",  action = actions.pasteLatestOtp },
  { mods = { "alt", "shift" },        key = "o",  action = actions.pasteLatestMailOtp },

  -- Shortcuts
  { mods = constants.hyperKeyMods,    key = "s",  action = actions.captureSongWithCochlea },
  { mods = constants.hyperKeyMods,    key = "r",  action = actions.receptor("r") },
  { mods = constants.hyperKeyMods,    key = "q",  action = actions.receptor("q") },
}

return M
