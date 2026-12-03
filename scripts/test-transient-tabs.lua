-- Plain Lua or Hammerspoon, with effects replaced at the system boundary.
local root = assert(arg and arg[1] or hs.configdir)
local settings, messages, timers, requests = {}, {}, {}, {}
local profile, browserRunning = "work", true
local response = {
  observations = {{window = "12", tab = "34", rule = "cli", status = "candidate"}},
  unavailableTabs = 0,
}
local fake = {
  settings = { get = function(k) return settings[k] end, set = function(k, v) settings[k] = v end },
  logger = { new = function()
    local function record(s) messages[#messages + 1] = s end
    return { i = record, w = record }
  end },
  configdir = root,
  application = { get = function() return browserRunning and {} or nil end },
  json = {
    encode = function(payload)
      assert(payload.browser == "com.google.Chrome" and payload.probe:find("location.href", 1, true))
      assert(payload.rules[1].id == "cli")
      return "encoded worker input"
    end,
    decode = function(output)
      assert(output == "worker response", "bad JSON")
      return response
    end,
  },
  timer = {
    doAfter = function(delay, fn)
      local timer = { delay = delay }
      timer.fire = function() timer.stop(); fn() end
      timer.stop = function() timers[timer] = nil end
      timers[timer] = true
      return timer
    end,
  },
  osascript = { applescript = function() error("browser automation must run asynchronously") end },
}
local function nextTimer()
  local timer = assert(next(timers), "expected an active timer")
  assert(next(timers, timer) == nil, "unexpected overlapping timers")
  return timer
end

local env = setmetatable({hs = fake, require = function(name)
  if name == "profiles.work.constants" then return {appBundleIds = {browser = "com.google.Chrome"}} end
  if name == "activeProfile" then return {name = profile} end
  if name == "helperFunctions" then
    return {runTask = function(path, args, callback, input)
      assert(path == "/usr/bin/osascript" and args[1] == "-l" and args[2] == "JavaScript")
      assert(args[3] == root .. "/profiles/work/transientTabsWorker.js")
      assert(input == "encoded worker input", "rules belong on stdin")
      local request = { finish = callback }
      request.terminate = function() request.terminated = true end
      requests[#requests + 1] = request
      return request
    end}
  end
  error(name)
end}, {__index = _G})
local observer = assert(loadfile(root .. "/profiles/work/transientTabs.lua", "t", env))()
observer.start()
assert(#requests == 0 and next(timers) == nil, "unconfigured observer must not inspect tabs")
local rules = {{id = "cli", host = "localhost", path = "/", query = {"state"}, contains = {"Signed in"}, close = true}}
observer.configure(rules)
assert(#requests == 1, "configured work observer must start")
observer.scan()
assert(#requests == 1, "a scan must not overlap an active process")
requests[1].finish(0, "worker response")
assert(observer.observations[1].tab == "34")
local fast = nextTimer()
fast.fire()
requests[2].finish(0, "worker response")
assert(#messages == 1, "unchanged observations should not flood logs")

response = { observations = {}, unavailableTabs = 0 }
nextTimer().fire()
requests[3].finish(0, "worker response")
assert(nextTimer().delay > fast.delay, "idle scans should back off")
nextTimer().fire()
requests[4].finish(1, "PRIVATE callback URL", "PRIVATE browser error")
assert(#observer.observations == 0 and nextTimer().delay > fast.delay, "failed scans must clear stale results and back off")

nextTimer().fire()
nextTimer().fire()
assert(requests[5].terminated, "a stalled automation process must be terminated")
observer.scan()
assert(#requests == 5, "a timed-out process must exit before another scan")
requests[5].finish(0, "worker response")
assert(nextTimer().delay > fast.delay, "timeouts must back off")

nextTimer().fire()
observer.configure(rules)
assert(requests[6].terminated and #requests == 6, "reconfiguration must cancel and wait for an active scan")
response = { observations = {{window = "12", tab = "34", rule = "cli", status = "closed"}}, unavailableTabs = 0 }
requests[6].finish(0, "worker response")
assert(#observer.observations == 0, "a cancelled scan must not publish a late callback")
nextTimer().fire()
requests[7].finish(0, "worker response")
assert(observer.observations[1].status == "closed")
browserRunning = false
nextTimer().fire()
assert(#requests == 7 and #observer.observations == 0, "a stopped browser must not launch and must clear observations")

for _, line in ipairs(messages) do assert(not line:find("PRIVATE", 1, true), "errors must not expose data") end
for _, bad in ipairs({
 {id = "bad", host = "example.com", path = "/done", pathPrefix = "/", contains = {}},
 {id = "bad", host = "example.com", path = "done", contains = {}},
 {id = "bad", host = "example.com", path = "/done?code=secret", contains = {}},
 {id = "bad", host = "example.com", path = "/done#fragment", contains = {}},
 {id = "bad", host = "example.com", contains = {}},
 {id = "bad", host = "*.example.com", pathPrefix = "/", contains = {}},
 {id = "bad", host = "example.com", pathPrefix = "login", contains = {}},
 {id = "bad", host = "example.com", pathPrefix = "/", contains = {""}},
 {id = "bad", host = "example.com", pathPrefix = "/", contains = "Success"},
 {id = "bad\nlog", host = "example.com", pathPrefix = "/", contains = {}},
 {id = "bad", host = "example.com", path = "/", contains = {"Success"}, close = "true"},
 {id = "bad", host = "example.com", path = "/", contains = {}, close = true},
 {id = "bad", host = "example.com", path = "/", contains = {}, query = {"key=secret"}},
 {id = "bad", host = "example.com", path = "/", contains = {}, query = {key = "secret"}},
}) do assert(not pcall(observer.configure, {bad}), "invalid rule accepted: " .. bad.id) end
observer.configure({})
assert(next(timers) == nil and #observer.observations == 0, "clearing rules must stop observation")
profile = "personal"
browserRunning = true
observer.configure(rules)
assert(next(timers) == nil and #requests == 7, "personal profile must never start observation")
print("Transient tab controller: lifecycle, cancellation, redaction, and validation passed")
