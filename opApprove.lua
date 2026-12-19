-- Approve 1Password writes that agents on the mini queue in op-broker. The
-- mini's notify hook writes the pending batch here over ssh (first line: the
-- request ids, then one summary per request, secrets masked). Agents on the
-- mini share the broker's socket, so an approval needs a proof they cannot
-- make: a Touch ID signature from op-approve-key over exactly the ids and
-- summaries shown (its public key went to the broker with the unlock), or,
-- when that fails (a window opened from the phone), the account password.
-- Enter approves, then Touch ID. Requests that arrive while the dialog is
-- open come up in the next one.
local M = {}
local log = hs.logger.new("opApprove", "info")
M.grace = 1.5 -- seconds a fresh dialog ignores clicks and keys
M.keyTool = "/etc/profiles/per-user/" .. os.getenv("USER") .. "/bin/op-approve-key"

local dir = os.getenv("HOME") .. "/.local/state/op-approve"
local file = dir .. "/request"
local open = false
local show

local function idArgs(flag, ids)
  local args = { "op-approve", flag }
  for id in ids:gmatch("%S+") do table.insert(args, id) end
  return args
end

local function report(code, out, err)
  local msg = (out ~= "" and out or err):gsub("%s+$", "")
  hs.alert.show("mini: " .. msg, code == 0 and 2 or 6)
  if code ~= 0 then log.e(msg) end
  return code == 0
end

-- Repeats `prompt` until an answer arrives after the grace period (an earlier
-- one is a stray keystroke from typing).
local function ask(prompt)
  local a, b
  repeat
    hs.application.launchOrFocus("Hammerspoon")
    local shown = hs.timer.secondsSinceEpoch()
    a, b = prompt()
  until hs.timer.secondsSinceEpoch() - shown >= M.grace
  return a, b
end

local function withPassword(ids, body)
  local button, password = ask(function()
    return hs.dialog.textPrompt("Approve 1Password changes on the mini?",
      body .. "\nTouch ID approval failed. Account password, then Enter, approves all of these.",
      "", "Approve", "Deny", true)
  end)
  local approve = button == "Approve" and password ~= ""
  require("opUnlock").sshWithInput(idArgs(approve and "--yes" or "--deny", ids),
    (approve and password or "") .. "\n", report)
end

local function decide(ids, body)
  local button = ask(function()
    return hs.dialog.blockAlert("Approve 1Password changes on the mini?",
      body .. "\nEnter, then Touch ID, approves all of these.", "Approve", "Deny", "informational")
  end)
  if button ~= "Approve" then
    require("opUnlock").sshWithInput(idArgs("--deny", ids), "\n", report)
    return
  end
  -- What gets signed: the ids with the summaries shown, one "id summary" line each.
  local message, lines = "op-broker approve\n", {}
  for line in (body .. "\n"):gmatch("([^\n]*)\n") do table.insert(lines, line) end
  local i = 0
  for id in ids:gmatch("%S+") do
    i = i + 1
    message = message .. id .. " " .. (lines[i] or "") .. "\n"
  end
  local signer = hs.task.new(M.keyTool, function(code, sig, err)
    if code ~= 0 then
      log.e("op-approve-key: " .. err)
      return withPassword(ids, body)
    end
    require("opUnlock").sshWithInput(idArgs("--signed", ids), sig, function(c, out, e)
      if not report(c, out, e) then withPassword(ids, body) end
    end)
  end, { "sign" })
  signer:setInput(message)
  signer:start()
end

show = function()
  if open then return end
  local f = io.open(file, "r")
  if not f then return end
  local text = f:read("*a")
  f:close()
  os.remove(file)
  local ids, body = text:match("^([^\n]*)\n(.*)$")
  if not ids or not ids:match("%S") then return end
  body = body:gsub("\n$", "")
  open = true
  hs.timer.doAfter(0, function()
    decide(ids, body)
    open = false
    show() -- a batch that arrived meanwhile
  end)
end

hs.fs.mkdir(dir)
M.watcher = hs.pathwatcher.new(dir, show):start()
return M
