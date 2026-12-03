-- Work-browser-scoped hotkeys dispatched on the active tab (by window title,
-- which is the tab's title) — the tab-group replacement for the old per-PWA
-- bindings. JS runs in the page via AppleScript (see browser.lua).
--
-- NOTE: Google Docs' menu bar ignores synthetic (untrusted) JS clicks, so
-- deleteCurrentGoogleDoc drives the real "Search the menus" UI (Option+/) with
-- genuine keystrokes instead.

local baseConstants = require("constants")
local constants = require("profiles.work.constants")
local browser = require("profiles.work.browser")
local helpers = require("helperFunctions")

local M = {}

local browserBundleId = constants.appBundleIds.browser

-- Re-send the hotkey's own keystroke without re-triggering it (see the
-- pass-through pattern in AGENTS.md).
local function passThrough(mods, key)
  helpers.disableHotkeysForApp(AppBasedHotkeyRegistry, browserBundleId)
  hs.eventtap.keyStroke(mods, key, 0)
  hs.timer.doAfter(0.2, function()
    local app = hs.application.frontmostApplication()
    if app and app:bundleID() == browserBundleId then
      helpers.enableHotkeysForApp(AppBasedHotkeyRegistry, browserBundleId)
    end
  end)
end

-- Synthetic-click helper prefixed onto JS payloads (mousedown+mouseup+click —
-- plain .click() is ignored by Gmail's side-panel tabs).
local jsClick = [[var clk=function(e){if(!e)return;
["mousedown","mouseup","click"].forEach(function(t){e.dispatchEvent(new MouseEvent(t,{bubbles:true}))});};
]]

local actions = {
  notesToggleSidebar = function()
    if not helpers.tryMenuItem({ "View", "Show Folders" })
        and not helpers.tryMenuItem({ "View", "Hide Folders" }) then
      helpers.reportError("Notes folders menu is unavailable.")
    end
  end,
  -- cmd+shift+\ — site-specific panel toggle (cmd+\ stays the general
  -- browser tab-strip sidebar everywhere)
  toggleSitePanel = function()
    if helpers.toggleVerdictSidebar(browserBundleId) then return end
    local title = browser.frontTitle()
    if title:find("Google Docs", 1, true) then
      -- Prefix match + getClientRects: in multi-tab docs the closed-state
      -- button is labeled "Show tabs & outlines, N tabs", and offsetParent
      -- is null for elements in fixed-position containers.
      browser.js(jsClick .. [[clk([...document.querySelectorAll(
        '[aria-label^="Hide tabs & outlines"],[aria-label^="Show tabs & outlines"]')]
        .find(function(e){return e.getClientRects().length}));]])
    elseif title:find("Confluence", 1, true) then
      -- Confluence's own sidebar shortcut. Caveat: like the native shortcut,
      -- it only toggles when focus is outside a text field - mid-edit it
      -- types a literal "[".
      hs.eventtap.keyStroke({}, "[", 0, hs.application.get(browserBundleId))
    elseif title:find("Slack", 1, true) then
      -- Slack enables its Cmd+Shift+D shortcut only in the desktop app.
      -- This button dispatches the same action without reaching the browser's shortcuts.
      browser.js([[(function() {
        if (location.hostname !== 'app.slack.com') return false;
        var button = [...document.querySelectorAll('[data-qa="floating_sidebars_toggle_button"]')]
          .find(function(e) { return e.getClientRects().length && !e.disabled; });
        if (!button) return false;
        button.click();
        return true;
      })()]])
    else
      passThrough({ "cmd", "shift" }, "\\")
    end
  end,

  -- cmd+\ — context-aware sidebar toggle
  toggleContextSidebar = function()
    local title = browser.frontTitle()
    if title:find("Gmail", 1, true) or title:find("Google Calendar", 1, true) then
      -- Google Tasks side panel (clicking its rail tab toggles open/closed)
      browser.js(jsClick .. [[clk(document.querySelector('[aria-label="Tasks"]'));]])
    else
      -- Fall back to the base-config behavior: the browser's vertical tab strip
      helpers.toggleVerticalTabs()
    end
  end,

  -- cmd+K — Gmail: focus search; elsewhere pass through (Slack web uses it natively)
  searchCurrentSite = function()
    local title = browser.frontTitle()
    if title:find("Gmail", 1, true) then
      browser.js([[var i=document.querySelector('input[aria-label="Search mail"]');
        if(i){i.focus();i.select();}]])
    else
      passThrough({ "cmd" }, "k")
    end
  end,

  -- esc — Gmail search results: clear the search; everywhere else pass through
  escapeOrClearGmailSearch = function()
    local title = browser.frontTitle()
    if title:find("Gmail", 1, true) and title:find("Search results", 1, true) then
      browser.js(jsClick .. [[var c=document.querySelector('button[aria-label="Clear search"]');
        if(c){clk(c);}else{location.hash="#inbox";}]])
    else
      passThrough({}, "escape")
    end
  end,

  -- Fetch new mail through Gmail's UI without a full browser reload.
  refreshGmail = function()
    if not browser.frontTitle():find("Gmail", 1, true) then
      passThrough({ "cmd", "shift" }, "r")
      return
    end
    local refreshed = browser.js([[(function() {
      if (location.hostname !== 'mail.google.com') return false;
      var refresh = [...document.querySelectorAll(
        '[role="button"][aria-label="Refresh"],button[aria-label="Refresh"]')]
        .find(function(e) {
          return e.getClientRects().length && getComputedStyle(e).visibility === 'visible' &&
            !e.disabled && e.getAttribute('aria-disabled') !== 'true';
        });
      if (!refresh) return false;
      refresh.click();
      return true;
    })()]])
    if refreshed ~= true then hs.alert.show("Gmail Refresh control unavailable") end
  end,

  -- Click Gmail's visible Undo notification, without stealing text input
  -- from an editor, search box, the address bar, or another website.
  undoGmail = function(mods, key)
    if browser.frontTitle():find("Gmail", 1, true) then
      local undone = browser.js([[(function() {
        if (location.hostname !== 'mail.google.com' || !document.hasFocus()) return false;
        var focused = document.activeElement;
        if (focused && (focused.isContentEditable ||
          focused.closest('input,textarea,select,[role="textbox"]'))) return false;
        var undo = [...document.querySelectorAll(
          '#link_undo[role="alert"][tabindex="0"],' +
          '[role="alert"] [role="link"],[role="alert"] button,[role="alert"] a,' +
          '[role="status"] [role="link"],[role="status"] button,[role="status"] a')]
          .find(function(e) {
            var rect = e.getBoundingClientRect();
            return e.textContent.trim() === 'Undo' && rect.width > 0 && rect.height > 0 &&
              rect.bottom > 0 && rect.right > 0 && rect.top < innerHeight && rect.left < innerWidth &&
              getComputedStyle(e).visibility === 'visible' && !e.disabled &&
              e.getAttribute('aria-disabled') !== 'true';
          });
        if (!undo) return false;
        undo.click();
        return true;
      })()]])
      if undone == true then return end
    end
    passThrough(mods, key)
  end,

  -- Slack DESKTOP app (kept alongside Slack web: Alex uses both)
  slackToggleSidebar = function()
    hs.eventtap.keyStroke({ "cmd", "shift" }, "d")
  end,
  slackSearch = function()
    hs.eventtap.keyStroke({ "cmd" }, "g")
  end,

  -- cmd+shift+backspace — Google Docs: move the current doc to trash.
  -- Docs menus reject untrusted clicks, so this types into the real
  -- "Search the menus" box (Option+/) with genuine keystrokes. Outside Docs
  -- the combo passes through (it's Chromium's Clear Browsing Data shortcut).
  deleteCurrentGoogleDoc = function()
    local title = browser.frontTitle()
    if not title:find("Google Docs", 1, true) then
      passThrough({ "cmd", "shift" }, "delete")
      return
    end
    local app = hs.application.get(browserBundleId)
    hs.eventtap.keyStroke({ "alt" }, "/", 0, app)
    hs.timer.doAfter(0.6, function()
      hs.eventtap.keyStrokes("move to trash")
      hs.timer.doAfter(0.8, function()
        hs.eventtap.keyStroke({}, "return", 0, app)
      end)
    end)
  end,
}

local browserOnly = { browserBundleId }
local slackOnly = { baseConstants.appBundleIds.slack }

M.definitions = {
  { mods = { "cmd" }, key = "\\", action = actions.notesToggleSidebar,
    only = { baseConstants.appBundleIds.notes } },
  { mods = { "cmd" },          key = "\\",     action = actions.toggleContextSidebar,     only = browserOnly },
  { mods = { "cmd", "shift" }, key = "\\",     action = actions.toggleSitePanel,          only = browserOnly },
  { mods = { "cmd" },          key = "k",      action = actions.searchCurrentSite,        only = browserOnly },
  { mods = {},                 key = "escape", action = actions.escapeOrClearGmailSearch, only = browserOnly },
  { mods = { "cmd", "shift" }, key = "r",      action = actions.refreshGmail,             only = browserOnly },
  { mods = {},        key = "u", action = function() actions.undoGmail({}, "u") end,        only = browserOnly },
  { mods = { "cmd" }, key = "z", action = function() actions.undoGmail({ "cmd" }, "z") end, only = browserOnly },
  { mods = { "cmd", "shift" }, key = "delete", action = actions.deleteCurrentGoogleDoc,   only = browserOnly },
  { mods = { "cmd" },          key = "\\",     action = actions.slackToggleSidebar,      only = slackOnly },
  { mods = { "cmd" },          key = "k",      action = actions.slackSearch,             only = slackOnly },
}

return M
