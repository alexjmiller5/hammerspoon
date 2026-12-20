-- Fake hs only; never shows a dialog or contacts the mini. Runs through the hs
-- CLI or plain `lua scripts/test-op-approve.lua` from the repo root.
local now, prompts = 0, 0
local fakeHs = {
  logger = { new = function() return { i = function() end, e = function() end } end },
  fs = { mkdir = function() end },
  pathwatcher = { new = function() return { start = function(self) return self end } end },
  timer = { secondsSinceEpoch = function() return now end },
  application = { launchOrFocus = function() end },
}
local env = setmetatable({ hs = fakeHs }, { __index = _G })
local dir = (rawget(_G, "hs") and hs.configdir) or "."
local opApprove = assert(loadfile(dir .. "/opApprove.lua", "t", env))()

-- Each answer is { seconds the dialog was up, button, password }.
local function ask(answers)
  prompts = 0
  return opApprove.ask(function()
    prompts = prompts + 1
    local a = table.remove(answers, 1)
    now = now + a[1]
    return a[2], a[3]
  end)
end

assert(ask({ { 0.2, "Approve" } }) == "Approve" and prompts == 1,
  "an Approve inside the grace period stands (a held Enter must not loop the dialog), got " .. prompts .. " prompts")
assert(ask({ { 0.2, "Deny" }, { 0.2, "Deny" }, { 3, "Deny" } }) == "Deny" and prompts == 3,
  "a Deny inside the grace period is a stray key: ask again")
assert(ask({ { 0.2, "Approve", "" }, { 0.2, "Approve", "pw" } }) == "Approve" and prompts == 2,
  "an early Approve with an empty password is a stray Enter: ask again")

print("op-approve: early Approve stands, early Deny and empty password re-ask")
