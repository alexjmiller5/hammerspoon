local M = { observations = {}, unavailableTabs = 0 }
local helpers = require("helperFunctions")
local log = hs.logger.new("TransientTabs", "info")
local retryDelay, idleDelay, failureDelay, scanTimeout = 3, 10, 30, 20
local rules, closeRules, timer, pending, lastSummary

local function isArray(value, limit)
  if type(value) ~= "table" or #value > limit then return false end
  local count = 0
  for index in pairs(value) do
    if type(index) ~= "number" or index < 1 or index > #value or index % 1 ~= 0 then return false end
    count = count + 1
  end
  return count == #value
end

local function validate(rules)
  assert(isArray(rules, 20), "Expected at most 20 rules")
  local ids = {}
  for _, rule in ipairs(rules) do
    assert(type(rule) == "table" and type(rule.id) == "string" and
      rule.id:match("^[%w_-]+$") and #rule.id <= 40 and not ids[rule.id], "Invalid rule id")
    ids[rule.id] = true
    assert(type(rule.host) == "string" and rule.host:match("^[%w.-]+$") and
      rule.host == rule.host:lower(), "Expected an exact lowercase host")
    assert((rule.path ~= nil) ~= (rule.pathPrefix ~= nil), "Choose path or pathPrefix")
    local path = rule.path or rule.pathPrefix
    assert(type(path) == "string" and path:sub(1, 1) == "/" and
      not path:find("[?#]"), "Expected a pathname without query or fragment")
    assert(isArray(rule.contains, 8), "Expected success phrases")
    assert(rule.close == nil or type(rule.close) == "boolean", "Expected a boolean close option")
    assert(not rule.close or #rule.contains > 0, "Closing requires success phrases")
    if rule.query ~= nil then
      assert(isArray(rule.query, 8), "Expected query parameter names")
      for _, name in ipairs(rule.query) do
        assert(type(name) == "string" and #name <= 100 and name:match("^[%w_.~-]+$"),
          "Expected a query parameter name")
      end
    end
    for _, phrase in ipairs(rule.contains) do
      assert(type(phrase) == "string" and #phrase > 0 and #phrase <= 300 and
        not phrase:find("[\r\n]"), "Invalid success phrase")
    end
  end
  return rules
end

local function clearObservations()
  M.observations = {}
  M.unavailableTabs = 0
end

local function schedule(delay)
  timer = hs.timer.doAfter(delay, function()
    timer = nil
    M.scan()
  end)
end

local function cancel(attempt)
  if attempt.deadline then attempt.deadline:stop() end
  if attempt.task then attempt.task:terminate() end
end

local function reportFailure()
  clearObservations()
  if lastSummary ~= "unavailable" then log.w("Transient tab scan unavailable") end
  lastSummary = "unavailable"
  schedule(failureDelay)
end

local function publish(result)
  M.observations = result.observations
  M.unavailableTabs = result.unavailableTabs
  local summary = {}
  if M.unavailableTabs > 0 then summary[1] = tostring(M.unavailableTabs) .. " tabs unavailable" end
  local waiting = false
  for _, row in ipairs(M.observations) do
    summary[#summary + 1] = row.window .. ":" .. row.tab .. " " .. row.rule .. " " .. row.status
    waiting = waiting or (row.status == "candidate" and closeRules[row.rule])
  end
  table.sort(summary)
  local current = table.concat(summary, ", ")
  if current ~= lastSummary and current ~= "" then log.i(current) end
  lastSummary = current
  schedule(waiting and retryDelay or idleDelay)
end

function M.scan()
  if not rules or pending then return end
  if timer then timer:stop(); timer = nil end
  local browser = require("profiles.work.constants").appBundleIds.browser
  if not hs.application.get(browser) then
    clearObservations()
    lastSummary = nil
    schedule(idleDelay)
    return
  end

  local dir = hs.configdir .. "/profiles/work/"
  local file = io.open(dir .. "transientTabs.js", "r")
  if not file then reportFailure(); return end
  local probe = file:read("*a")
  file:close()
  if not probe then reportFailure(); return end

  local attempt = {}
  pending = attempt
  local function finished(code, output)
    if attempt.deadline then attempt.deadline:stop() end
    pending = nil
    if attempt.cancelled then
      if rules then schedule(0) end
    elseif attempt.timedOut or code ~= 0 then
      reportFailure()
    else
      local ok, result = pcall(hs.json.decode, output)
      if ok and type(result) == "table" and type(result.observations) == "table" and
          type(result.unavailableTabs) == "number" then
        publish(result)
      else
        reportFailure()
      end
    end
    return true
  end
  attempt.task = helpers.runTask("/usr/bin/osascript", { "-l", "JavaScript", dir .. "transientTabsWorker.js" },
    finished, hs.json.encode({ browser = browser, rules = rules, probe = probe }))
  if attempt.task then
    attempt.deadline = hs.timer.doAfter(scanTimeout, function()
      attempt.timedOut = true
      cancel(attempt)
    end)
  end
end

function M.stop()
  rules = nil
  if timer then timer:stop(); timer = nil end
  if pending and not pending.cancelled then
    pending.cancelled = true
    if not pending.timedOut then cancel(pending) end
  end
  clearObservations()
  lastSummary = nil
end

function M.start()
  M.stop()
  if require("activeProfile").name ~= "work" then return M end
  local configured = hs.settings.get("transientTabs.rules")
  if configured == nil then return M end
  if not pcall(validate, configured) then log.w("Invalid transient tab rules; scan skipped"); return M end
  if #configured > 0 then
    rules, closeRules = configured, {}
    for _, rule in ipairs(rules) do closeRules[rule.id] = rule.close == true end
    M.scan()
  end
  return M
end

function M.configure(configured)
  validate(configured)
  hs.settings.set("transientTabs.rules", configured)
  return M.start()
end

return M
