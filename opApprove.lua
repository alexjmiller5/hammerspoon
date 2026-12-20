-- Approve 1Password writes that agents on the mini queue in op-broker. The
-- mini's notify hook writes the pending batch here over ssh (first line: the
-- request ids, then summaries). Only the ids are trusted: the text shown and
-- signed comes from the broker itself (`op-approve --show`), one line per
-- request with its nonce, request hash and summary, secrets masked. Agents on
-- the mini share the broker's socket, so an approval needs a proof they cannot
-- make: a Touch ID signature from op-approve-key over exactly that text, or,
-- when that fails (a window opened from the phone), the account password.
-- Enter approves, then Touch ID. Requests that arrive while the dialog is
-- open come up in the next one.
local M = {}
local log = hs.logger.new("opApprove", "info")
M.grace = 1.5 -- seconds a fresh dialog ignores Deny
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

-- Repeats `prompt` while a Deny (or an Approve with an empty password) lands
-- inside the grace period: a stray keystroke from typing. Any other Approve
-- stands at once, since Touch ID or the password still gates it; re-asking
-- made a quick or held Enter bring the dialog back over and over.
function M.ask(prompt)
  local a, b
  repeat
    hs.application.launchOrFocus("Hammerspoon")
    local shown = hs.timer.secondsSinceEpoch()
    a, b = prompt()
  until (a == "Approve" and b ~= "") or hs.timer.secondsSinceEpoch() - shown >= M.grace
  return a, b
end
local ask = M.ask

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

local function decide(ids, message)
  -- Shown: each line's summary, after "id nonce hash ".
  local shown = {}
  for line in message:gmatch("[^\n]+") do
    local summary = line:match("^%S+ %S+ %S+ (.*)$")
    if summary then table.insert(shown, summary) end
  end
  local body = table.concat(shown, "\n")
  local button = ask(function()
    return hs.dialog.blockAlert("Approve 1Password changes on the mini?",
      body .. "\nEnter, then Touch ID, approves all of these.", "Approve", "Deny", "informational")
  end)
  if button ~= "Approve" then
    require("opUnlock").sshWithInput(idArgs("--deny", ids), "\n", report)
    return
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
  local ids = text:match("^([^\n]*)")
  if not ids or not ids:match("^[%x ]+$") or not ids:match("%x") then return end
  open = true
  require("opUnlock").sshWithInput(idArgs("--show", ids), "", function(code, message, err)
    hs.timer.doAfter(0, function()
      if code ~= 0 then report(code, message, err)
      elseif message:find("\n%S") then decide(ids, message) end -- else: nothing left pending
      open = false
      show() -- a batch that arrived meanwhile
    end)
  end)
end

hs.fs.mkdir(dir)
M.watcher = hs.pathwatcher.new(dir, show):start()
return M
