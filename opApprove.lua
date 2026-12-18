-- Approve 1Password writes that agents on the mini queue in op-broker. The
-- mini's notify hook writes the pending batch here over ssh (first line: the
-- request ids, then one line per command, secrets masked); this shows them
-- with Approve as the default button, so Enter approves the listed batch,
-- then runs `op-approve --yes|--deny <ids>` on the mini. Requests that arrive
-- while the dialog is open come up in the next one.
local M = {}
local log = hs.logger.new("opApprove", "info")
M.host = "mac-mini-tailscale"
M.grace = 1.5 -- seconds a fresh dialog ignores clicks and keys

local dir = os.getenv("HOME") .. "/.local/state/op-approve"
local file = dir .. "/request"
local open = false

local function decide(ids, approve)
  local args = { "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", M.host, "op-approve",
    approve and "--yes" or "--deny" }
  for id in ids:gmatch("%S+") do table.insert(args, id) end
  hs.task.new("/usr/bin/ssh", function(code, out, err)
    local msg = (out ~= "" and out or err):gsub("%s+$", "")
    hs.alert.show("mini: " .. msg, code == 0 and 2 or 6)
    if code ~= 0 then log.e(msg) end
  end, args):start()
end

local function show()
  if open then return end
  local f = io.open(file, "r")
  if not f then return end
  local text = f:read("*a")
  f:close()
  os.remove(file)
  local ids, body = text:match("^([^\n]*)\n(.*)$")
  if not ids or not ids:match("%S") then return end
  open = true
  hs.timer.doAfter(0, function()
    local button
    repeat -- an answer within the grace period is a stray keystroke from typing: ask again
      hs.application.launchOrFocus("Hammerspoon")
      local shown = hs.timer.secondsSinceEpoch()
      button = hs.dialog.blockAlert("Approve 1Password changes on the mini?",
        body .. "\nEnter approves all of these.", "Approve", "Deny", "warning")
    until hs.timer.secondsSinceEpoch() - shown >= M.grace
    open = false
    decide(ids, button == "Approve")
    show() -- a batch that arrived meanwhile
  end)
end

hs.fs.mkdir(dir)
M.watcher = hs.pathwatcher.new(dir, show):start()
return M
