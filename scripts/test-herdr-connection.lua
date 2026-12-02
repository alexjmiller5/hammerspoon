-- Run with plain Lua from any machine, or through hs -c.
local root = arg and arg[1] or hs.configdir
local callbacks, timers, alerts, calls = {}, {}, {}, {}
local terminated = 0
local helpers = {
  runTask = function(path, args, callback, input)
    calls[#calls + 1] = { path = path, args = args, input = input }
    callbacks[#callbacks + 1] = callback
    return { terminate = function() terminated = terminated + 1 end }
  end,
  reportError = function(message) alerts[#alerts + 1] = message end,
}
local world = { spaces = {{ id = "remote/space", machine = "remote", active = true,
  tabs = {{ id = "remote/tab", active = true }} }} }
local responses = {
  world = world,
  online = { machines = {{ name = "remote", state = "connected" }} },
  offline = { machines = {{ name = "remote", state = "disconnected" }} },
  pong = { result = { value = false, version = 0 } },
  bad = { error = { message = "unavailable" }, result = {} },
  changed = { spaces = {{ id = "other", active = true, tabs = {} }} },
  localworld = { spaces = {{ id = "local", active = true, tabs = {} }} },
  empty = {},
}
local fakeHs = {
  json = {
    decode = function(value) return assert(responses[value]) end,
    encode = function(value)
      assert(value.method == "doc.get" and value.params.on == "remote")
      return "probe"
    end,
  },
  timer = { doAfter = function(seconds, callback)
    assert(seconds == 1.5)
    local timer = { callback = callback, stop = function() end }
    timers[#timers + 1] = timer
    return timer
  end },
}
local env = setmetatable({ hs = fakeHs, require = function(name)
  if name == "helperFunctions" then return helpers end
  return require(name)
end }, { __index = _G })
local guard = assert(loadfile(root .. "/herdrConnection.lua", "t", env))()
local acted = 0
local function action() acted = acted + 1 end
local function reply(value, code) callbacks[#callbacks](code or 0, value, "") end

guard.run("new", action)
assert(calls[1].path:match("/herdr%-app$"), "Preflight must avoid Python startup")
assert(acted == 0, "Do not mutate before the read-only check")
reply("world"); reply("offline")
assert(acted == 0 and alerts[#alerts]:match("disconnected"))

guard.run("close", action)
reply("world"); reply("online")
assert(calls[#calls].args[1] == "connect" and calls[#calls].input == "probe\n")
reply("pong"); reply("world")
assert(acted == 1, "Healthy remote action should run once")

guard.run("new", action)
local before = #calls
local late = callbacks[#callbacks]
guard.run("new", action)
assert(#calls == before, "Repeated keys must not queue mutations")
timers[#timers].callback()
assert(terminated == 1 and acted == 1)

guard.run("new", action)
local current = #calls
late(0, "world", "")
assert(#calls == current and acted == 1, "Late callback must not affect a newer key")
reply("world"); reply("online"); reply("pong"); reply("changed")
assert(acted == 1 and alerts[#alerts]:match("selection changed"))

guard.run("new", action)
reply("localworld")
assert(acted == 2, "Local actions must not probe a remote machine")

guard.run("split-right", action)
reply("world"); reply("online"); reply("bad")
assert(acted == 2 and not guard.pending, "RPC errors must fail closed")
for _, response in ipairs({"invalid", "empty"}) do
  guard.run("new", action)
  reply(response)
  assert(acted == 2, "Malformed responses must fail closed")
end
guard.run("new", action)
reply("", 1)
assert(acted == 2 and not guard.pending, "Process failure must clear the guard")

guard.run("reopen", action)
assert(calls[#calls].path:match("/herdr%-native$") and calls[#calls].args[1] == "check-connection")
reply("")
assert(acted == 3, "Restore keeps its archive-aware preflight")
print("Connection guard: fast dispatch, offline, timeout, late keys, selection, local and failures passed")

-- Exercise the real Cmd+T/Cmd+W definitions through the real guard.
fakeHs.logger = { new = function() return {} end }
local definitionsEnv = setmetatable({ hs = fakeHs, require = function(name)
  if name == "herdrConnection" then return guard end
  if name == "helperFunctions" then return helpers end
  if name == "windowManagement" then return {} end
  if name == "constants" then
    return assert(loadfile(root .. "/constants.lua", "t", { hs = { configdir = root }, os = os }))()
  end
  error("Unexpected dependency: " .. name)
end }, { __index = _G })
local definitions = assert(loadfile(root .. "/appBasedHotkeys.lua", "t", definitionsEnv))().definitions
for _, expected in ipairs({ {"t", "tab.new"}, {"w", "compact-terminals-bar.close"} }) do
  local binding
  for _, def in ipairs(definitions) do
    if def.key == expected[1] and table.concat(def.mods, "+") == "cmd"
      and def.only and def.only[1] == "dev.herdr.app" then
      assert(not binding, "One native binding per key")
      binding = def
    end
  end
  assert(binding)
  local start = #calls
  binding.action()
  assert(#calls == start + 1 and calls[#calls].args[1] == "ls")
  reply("world"); reply("online"); reply("pong"); reply("world")
  assert(#calls == start + 5 and calls[#calls].args[2] == expected[2])
  for i = start + 1, #calls do
    assert(not calls[i].path:match("/herdr%-native$"), "Create/close preflight must not start Python")
  end
  start = #calls
  binding.action()
  reply("world"); reply("offline")
  assert(#calls == start + 2, "Offline key must not create or close a tab")
end
print("Actual Cmd+T and Cmd+W bindings: guarded fast path and offline rejection passed")
