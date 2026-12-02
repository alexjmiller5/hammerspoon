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
  local function probe(machine, remote, revalidate)
    local state = remote and remote.state or "unavailable"
    assert(type(state) == "string")
    if state ~= "connected" then
      finish(false, machine .. " is " .. state:gsub("_", " ") .. ". Action cancelled. Cmd+Shift+R reconnects.")
      return
    end
    local input = hs.json.encode({ jsonrpc = "2.0", id = 1, method = "doc.get",
      params = { name = "herdr-hotkey-check", on = machine } }) .. "\n"
    query("hc", { "connect" }, function(response)
      assert(type(response.result) == "table")
      revalidate()
    end, input)
  end
  local function unchanged(ok)
    finish(ok, "Herdr selection changed during the check. Action cancelled; press the shortcut again.")
  end

  if action == "reopen" then
    local function latest()
      local state = os.getenv("HERDR_NATIVE_STATE_DIR") or
        ((os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")) .. "/herdr-native")
      local file, _, errno = io.open(state .. "/archive.json", "r")
      if not file then assert(errno == 2); return end
      local content = file:read("*a")
      file:close()
      assert(type(content) == "string" and content:match("^%s*%["))
      local history = hs.json.decode(content)
      assert(type(history) == "table")
      -- Reject objects and sparse arrays rather than interpreting them as empty history.
      local count = 0
      for key, entry in pairs(history) do
        count = count + 1
        assert(type(key) == "number" and key >= 1 and key % 1 == 0 and type(entry) == "table")
      end
      assert(count == #history)
      local entry = history[#history]
      if entry then
        assert(type(entry.id) == "string" and entry.id ~= "")
        assert(entry.machine == nil or type(entry.machine) == "string")
        if entry.machine and entry.machine ~= "" then
          assert(type(entry.machine_id) == "string" and entry.machine_id ~= "")
        end
      end
      return entry
    end
    local ok, entry = pcall(latest)
    if not ok then finish(false, unavailable); return end
    if not entry or not entry.machine or entry.machine == "" then finish(true); return end
    query("hc", { "machine", "ls" }, function(catalog)
      assert(type(catalog.machines) == "table")
      local remote
      for _, candidate in ipairs(catalog.machines) do
        if candidate.id == entry.machine_id then remote = candidate; break end
      end
      if not remote then
        finish(false, "Saved machine is unavailable. Action cancelled; history retained.")
        return
      end
      assert(type(remote.name) == "string" and remote.name ~= "")
      probe(remote.name, remote, function()
        local current = latest()
        unchanged(current ~= nil and current.id == entry.id)
      end)
    end)
    return
  end

  query("herdr-app", { "ls" }, function(world)
    local machine, spaceId, tabId = selection(world)
    if not machine then finish(true); return end
    query("hc", { "machine", "ls" }, function(catalog)
      assert(type(catalog.machines) == "table")
      local remote
      for _, candidate in ipairs(catalog.machines) do
        if candidate.name == machine then remote = candidate; break end
      end
      probe(machine, remote, function()
        query("herdr-app", { "ls" }, function(current)
          local currentMachine, currentSpace, currentTab = selection(current)
          unchanged(currentMachine == machine and currentSpace == spaceId and currentTab == tabId)
        end)
      end)
    end)
  end)
end

return M
