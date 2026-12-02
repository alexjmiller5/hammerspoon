local helpers = require("helperFunctions")
local M = {}
local bin = "/etc/profiles/per-user/" .. os.getenv("USER") .. "/bin/"
local unavailable = "Herdr is busy or unavailable. Action cancelled."

local function selection(world)
  assert(type(world.spaces) == "table")
  for _, space in ipairs(world.spaces) do
    if space.active then
      for _, tab in ipairs(space.tabs) do
        if tab.active then return space.machine, space.id, tab.id end
      end
      return space.machine, space.id
    end
  end
end

function M.run(action, continuation)
  if M.pending then
    helpers.reportError("Checking the connection. No additional action queued.")
    return
  end
  local request = {}
  M.pending = request
  local function finish(ok, message)
    if M.pending ~= request then return end
    M.pending = nil
    if request.timer then request.timer:stop() end
    if ok then continuation() else helpers.reportError(message) end
  end
  request.timer = hs.timer.doAfter(1.5, function()
    finish(false, "Herdr connection check timed out. Action cancelled; try Cmd+Shift+R.")
    -- Only the read-only probe is terminated, never a create/close operation.
    if request.task then request.task:terminate() end
  end)

  -- Restore needs the durable archive's machine identity, not the focused tab.
  if action == "reopen" then
    request.task = helpers.runTask(bin .. "herdr-native", { "check-connection", "--action", action }, function(code, _, err)
      finish(code == 0, err ~= "" and err:gsub("%s+$", "") or unavailable)
      return true
    end)
    return
  end

  -- Keep the per-key read-only check async without starting a Python interpreter.
  local function query(binary, args, callback, input)
    request.task = helpers.runTask(bin .. binary, args, function(code, out)
      if M.pending ~= request then return true end
      if code ~= 0 then finish(false, unavailable); return true end
      local ok = pcall(function()
        local value = hs.json.decode(out)
        assert(type(value) == "table" and not value.error)
        callback(value)
      end)
      if not ok then finish(false, unavailable) end
      return true
    end, input)
  end
  query("herdr-app", { "ls" }, function(world)
    local machine, spaceId, tabId = selection(world)
    if not machine then finish(true); return end
    query("hc", { "machine", "ls" }, function(catalog)
      assert(type(catalog.machines) == "table")
      local state = "unavailable"
      for _, remote in ipairs(catalog.machines) do
        if remote.name == machine then state = remote.state; break end
      end
      if state ~= "connected" then
        finish(false, machine .. " is " .. state:gsub("_", " ") .. ". Action cancelled. Cmd+Shift+R reconnects.")
        return
      end
      local probe = hs.json.encode({ jsonrpc = "2.0", id = 1, method = "doc.get",
        params = { name = "herdr-hotkey-check", on = machine } }) .. "\n"
      query("hc", { "connect" }, function(response)
        assert(type(response.result) == "table")
        query("herdr-app", { "ls" }, function(current)
          local currentMachine, currentSpace, currentTab = selection(current)
          if currentMachine ~= machine or currentSpace ~= spaceId or currentTab ~= tabId then
            finish(false, "Herdr selection changed during the check. Action cancelled; press the shortcut again.")
          else
            finish(true)
          end
        end)
      end, probe)
    end)
  end)
end

return M
