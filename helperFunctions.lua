local log = hs.logger.new("HelperFunctions", "debug")

local constants = require("constants")
local hyperKey = require("hyperKey")

local M = {}

function M.reportError(message)
  log.e(message)
  hs.alert.show(message)
end

-- Check at the point of use: symlinks, removable files and permissions can change.
function M.requirePath(path, kind)
  kind = kind or "file"
  local attr = type(path) == "string" and path ~= "" and hs.fs.attributes(path)
  local valid = attr and attr.mode == (kind == "directory" and "directory" or "file")
  if valid and kind == "executable" then
    valid = attr.permissions:find("x", 1, true) ~= nil
  elseif valid and kind == "file" then
    local file = io.open(path, "rb")
    valid = file ~= nil
    if file then file:close() end
  end
  if valid then return path end
  M.reportError("Missing or inaccessible " .. kind .. ": " .. tostring(path))
end

-- receptor://recept?text=...&source=... - Receptor.app's deep link (see the
-- receptor repo's Shared/DeepLink.swift). Percent-encodes per RFC 3986.
function M.receptorURL(text, source)
  local function enc(s)
    return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", string.byte(c)) end))
  end
  return "receptor://recept?text=" .. enc(text) .. "&source=" .. enc(source)
end

-- An installed app's main executable, located through its bundle ID so no
-- install path is assumed. Returns the bundle ID itself when the app is
-- missing, which requirePath then reports by name.
function M.appExecutable(bundleID)
  local bundle = hs.application.pathForBundleID(bundleID)
  local info = bundle and hs.application.infoForBundleID(bundleID)
  local executable = info and info.CFBundleExecutable
  return executable and (bundle .. "/Contents/MacOS/" .. executable) or bundleID
end

function M.openFolder(path)
  if M.requirePath(path, "directory") then
    M.runTask("/usr/bin/open", { path })
  end
end

function M.runTask(path, args, callback, input)
  if not M.requirePath(path, "executable") then
    if callback then callback(-1, "", "Executable unavailable") end
    return
  end
  local function finished(code, out, err)
    -- A callback can acknowledge an intentional failure (such as a timeout).
    local handled = callback and callback(code, out, err)
    if code ~= 0 and handled ~= true then M.reportError(path .. " failed (exit " .. tostring(code) .. ")") end
  end
  local task = hs.task.new(path, finished, args or {})
  if task and input then task:setInput(input) end
  if not task or not task:start() then
    finished(-1, "", "Could not start process")
    return
  end
  return task
end

-- Use the system output unless the caller explicitly chooses another device.
function M.playAudioFileByPath(soundPath, device)
  if not M.requirePath(soundPath) then return false end
  local sound = hs.sound.getByFile(soundPath)
  if not sound then
    M.reportError("Cannot decode audio: " .. soundPath)
    return false
  end
  if device and not sound:device(device) then
    M.reportError("Audio output unavailable: " .. device)
    return false
  end
  if not sound:play() then
    M.reportError("Cannot play audio: " .. soundPath)
    return false
  end
  return true
end

-- Attempts to select a menu item on the frontmost application.
-- Returns true on success, false on failure.
function M.tryMenuItem(menuPath)
    local frontApp = hs.application.frontmostApplication()
    if not frontApp then return false end

    return pcall(function()
        if not frontApp:selectMenuItem(menuPath) then
            error("Menu item not found or action failed.")
        end
    end)
end

-- The native window title announces the active group. Strip the actual page
-- title first so page text cannot impersonate that announcement; never match a group name.
function M.newChromiumTab()
    local app = hs.application.frontmostApplication()
    local bundleID = app and app:bundleID()
    if bundleID ~= constants.appBundleIds.chrome and bundleID ~= constants.appBundleIds.island then return end
    local window = app:focusedWindow()
    local grouped = false
    if window then
        local ok, title = hs.osascript.applescript('tell application id "' .. bundleID ..
            '"\nset t to active tab of front window\nset tabTitle to title of t\n' ..
            'if tabTitle is "" then set tabTitle to URL of t\nreturn tabTitle\nend tell')
        local nativeTitle = window:title() or ""
        if ok and type(title) == "string" and nativeTitle:sub(1, #title) == title then
            grouped = nativeTitle:sub(#title + 1):match("^ %- Part of .+ %- .+$") ~= nil
        end
    end
    if grouped and (M.tryMenuItem({ "Tab", "New Tab Below" })
        or M.tryMenuItem({ "Tab", "New Tab to the Right" })) then return end
    if not M.tryMenuItem({ "File", "New Tab" }) then
        M.reportError("The browser could not open a new tab.")
    end
end

-- Bind a list of global hotkeys immediately
function M.bindGlobalHotkeys(definitions)
    if not definitions then return end
    for _, hk in ipairs(definitions) do
        if hk.mods == constants.hyperKeyMods and hyperKey.enabled() then
            hyperKey.bind(hk.key, hk.action)
        else
            hs.hotkey.bind(hk.mods, hk.key, hk.action)
        end
    end
end

-- Logic for the AppWatcher to swap active keys
function M.updateActiveAppHotkeys(app, registry, previousBundleID)
    local newBundleID = app and app:bundleID() or nil

    if newBundleID == previousBundleID then return previousBundleID end

    -- Undo previous app
    if previousBundleID and registry[previousBundleID] then
        local prev = registry[previousBundleID]
        for _, hk in ipairs(prev.only) do hk:disable() end
        for _, hk in ipairs(prev.except) do hk:enable() end
    end

    -- Apply new app
    if newBundleID and registry[newBundleID] then
        local new = registry[newBundleID]
        for _, hk in ipairs(new.only) do hk:enable() end
        for _, hk in ipairs(new.except) do hk:disable() end
    end

    return newBundleID
end

-- Temporarily disable all hotkeys for a bundle ID (for pass-through scenarios)
function M.disableHotkeysForApp(registry, bundleID)
    if not (bundleID and registry[bundleID]) then return end
    local entry = registry[bundleID]
    for _, hk in ipairs(entry.only) do hk:disable() end
    for _, hk in ipairs(entry.except) do hk:disable() end
end

-- Restore hotkeys for a bundle ID to "app is active" state after pass-through.
-- only-mode hotkeys get re-enabled; except-mode hotkeys stay disabled.
function M.enableHotkeysForApp(registry, bundleID)
    if not (bundleID and registry[bundleID]) then return end
    local entry = registry[bundleID]
    for _, hk in ipairs(entry.only) do hk:enable() end
end

-- Adds definitions to the registry (state) for the App Watcher to use later.
-- sourceDefinitions is a flat list where each entry has `only` or `except` bundle ID lists.
function M.registerAppBasedHotkeys(targetRegistry, sourceDefinitions)
    if not sourceDefinitions then return end

    for _, def in ipairs(sourceDefinitions) do
        if type(def.action) ~= "function" then
            print(string.format("⚠️ ERROR: Action is nil for key: %s", tostring(def.key)))
            goto continue
        end

        local hk = hs.hotkey.new(def.mods, def.key, def.action)

        if def.only then
            for _, bundleID in ipairs(def.only) do
                if not targetRegistry[bundleID] then
                    targetRegistry[bundleID] = { only = {}, except = {} }
                end
                table.insert(targetRegistry[bundleID].only, hk)
            end
        elseif def.except then
            hk:enable()
            for _, bundleID in ipairs(def.except) do
                if not targetRegistry[bundleID] then
                    targetRegistry[bundleID] = { only = {}, except = {} }
                end
                table.insert(targetRegistry[bundleID].except, hk)
            end
        else
            print(string.format("⚠️ ERROR: Definition missing 'only' or 'except' for key: %s", tostring(def.key)))
        end

        ::continue::
    end
end

-- Chromium's vertical tab strip, through its View menu item (the title names
-- the next state). Neither item means vertical tabs are off or renamed.
function M.toggleVerticalTabs()
  if not (M.tryMenuItem({ "View", "Collapse Vertical Tabs" })
      or M.tryMenuItem({ "View", "Expand Vertical Tabs" })) then
    M.reportError("No Collapse/Expand Vertical Tabs item in the View menu")
  end
end


-- Same in-process Chromium JavaScript path used by the work browser helpers.
function M.browserJS(bundleID, code)
  local function quote(value)
    return '"' .. value:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"'
  end
  local ok, result = hs.osascript.applescript('tell application id ' .. quote(bundleID)
    .. ' to execute active tab of front window javascript ' .. quote(code))
  return ok and result or nil
end

-- Send the site its own shortcut without activating Chromium's tab-strip binding.
function M.sendIrisSidebarShortcut(bundleID, origin)
  local front = hs.application.frontmostApplication()
  if not origin or not front or front:bundleID() ~= bundleID then return false end
  return M.browserJS(bundleID, string.format([[(function() {
    if (location.origin !== %q || !document.hasFocus()) return false;
    return !(document.activeElement || document.body).dispatchEvent(new KeyboardEvent('keydown', {
      key: String.fromCharCode(92), code: 'Backslash', metaKey: true,
      bubbles: true, cancelable: true
    }));
  })()]], origin)) == true
end

-- true consumes the shortcut on a Verdict page, even while a control is unavailable.
function M.toggleVerdictSidebar(bundleID)
  local front = hs.application.frontmostApplication()
  if not front or front:bundleID() ~= bundleID then return false end
  return M.browserJS(bundleID, [[(function() {
    if (!/^\/r\/[^/]+\/?$/.test(location.pathname) ||
        !document.body.classList.contains('vd-review')) return false;
    var focused = document.activeElement;
    if (!document.hasFocus() || (focused && (focused.isContentEditable ||
        focused.closest('input,textarea,select,[role="textbox"]')))) return true;
    var controlled = document.getElementById('vd-pane-body');
    if (!controlled) return true;
    var buttons = [...document.querySelectorAll(
      'button#vd-pane-toggle[data-action="toggle-review-controls"][aria-controls="vd-pane-body"]')];
    if (!buttons.length) buttons = [...document.querySelectorAll(
      'aside.vd-bar > .vd-pane-head > button.vd-pane-toggle[type="button"][aria-controls="vd-pane-body"]:not([id]):not([data-action])')];
    buttons = buttons.filter(function(e) {
        var rect = e.getBoundingClientRect();
        var panel = e.closest('aside.vd-bar');
        var expanded = e.getAttribute('aria-expanded');
        return panel && panel.contains(controlled) &&
          e.getAttribute('aria-label') === (expanded === 'true' ? 'Collapse review controls' : 'Expand review controls') &&
          rect.width > 0 && rect.height > 0 && rect.bottom > 0 && rect.right > 0 &&
          rect.top < innerHeight && rect.left < innerWidth &&
          getComputedStyle(e).visibility === 'visible' && !e.disabled &&
          e.getAttribute('aria-disabled') !== 'true' &&
          ['true', 'false'].includes(e.getAttribute('aria-expanded'));
      });
    if (buttons.length === 1) buttons[0].click();
    return true;
  })()]]) == true
end

return M
