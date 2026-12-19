-- Unlock 1Password on the mini from this laptop. The mini asks over ssh by
-- dropping the reason into ~/.local/state/op-unlock/request (`op-unlock
-- request`; an `hs -c` call from an ssh session wedges Hammerspoon's IPC
-- port, so a watched file is the transport); this shows a secure prompt,
-- then runs `op-unlock --stdin <hours>` on the mini with the password on
-- stdin. The password lives in this process, the ssh channel and the mini's
-- `op signin`; it is never written anywhere. The approver key's public half
-- (op-approve-key pubkey) follows it as a second line.
local M = {}
local log = hs.logger.new("opUnlock", "info")
M.host = "mac-mini-tailscale"
M.hours = 24
M.grace = 1.5 -- seconds a fresh prompt ignores Cancel

local function trim(s) return (tostring(s or ""):gsub("%s+$", "")) end

-- Run ssh with one line on stdin. For a non-streaming hs.task the input must
-- be set BEFORE start (set afterwards, ssh receives nothing); stdin closes by
-- itself once the data is written.
function M.sshWithInput(args, input, callback)
  local task = hs.task.new("/usr/bin/ssh", callback,
    { "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", M.host, table.unpack(args) })
  task:setInput(input)
  task:start()
  return task
end

-- One prompt at a time: requests that arrive while it is open, or while the
-- mini signs in, are covered by that unlock. A mini that never answers stops
-- blocking after `signinTimeout` seconds (its own sign-in gives up at 60).
M.signinTimeout = 90
local function now() return hs.timer.secondsSinceEpoch() end

local function unlock(password)
  M.busyUntil = now() + M.signinTimeout
  -- The approver key rides along, so approvals in this window take Touch ID (opApprove.lua).
  local key, ok = hs.execute(require("opApprove").keyTool .. " pubkey")
  if not ok then log.w("no approver key; approvals will need the password: " .. tostring(key)); key = "" end
  M.sshWithInput({ "op-unlock", "--stdin", tostring(M.hours) }, password .. "\n" .. trim(key) .. "\n", function(code, out, err)
    M.busyUntil = nil
    if code == 0 then
      hs.alert.show("mini " .. trim(out))
    else
      hs.alert.show("mini unlock failed: " .. trim(err ~= "" and err or out), 4)
      log.e(trim(err))
    end
  end)
end

function M.request(reason)
  if M.busyUntil and now() < M.busyUntil then
    log.i("unlock already in progress; dropped request: " .. tostring(reason))
    return "busy"
  end
  M.busyUntil = math.huge -- until the prompt is answered
  -- Deferred so the watcher callback returns before the dialog blocks.
  hs.timer.doAfter(0, function()
    local button, password
    repeat -- a Cancel within the grace period is a stray keystroke from typing: ask again
      hs.application.launchOrFocus("Hammerspoon")
      local shown = now()
      button, password = hs.dialog.textPrompt(
        "Unlock 1Password on the mini",
        (reason or "an agent asked") .. "\n\nAccount password; memory only, " .. M.hours .. "h window.",
        "", "Unlock", "Cancel", true)
    until (button == "Unlock" and password ~= "") or now() - shown >= M.grace
    if button == "Unlock" and password ~= "" then unlock(password) else M.busyUntil = nil end
  end)
  return "queued"
end

-- Transport: the mini writes the reason here over ssh; the file is consumed.
local requestDir = os.getenv("HOME") .. "/.local/state/op-unlock"
local requestFile = requestDir .. "/request"
hs.fs.mkdir(requestDir)
M.watcher = hs.pathwatcher.new(requestDir, function()
  local f = io.open(requestFile, "r")
  if not f then return end
  local reason = f:read("*a")
  f:close()
  os.remove(requestFile)
  if reason and reason ~= "" then M.request(reason) end
end):start()

return M
