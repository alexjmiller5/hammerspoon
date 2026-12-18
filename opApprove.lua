-- Approve 1Password writes that agents on the mini queue in op-broker. The
-- mini's notify hook writes the pending batch here over ssh (first line: the
-- request ids, then one line per command, secrets masked); this shows them
-- with a secure password field and Approve as the default button: the broker
-- accepts an approval only with the 1Password account password (agents on the
-- mini share its socket but never see the password), so typing it and Enter
-- approves the listed batch. Then runs `op-approve --yes|--deny <ids>` on the
-- mini, the password on stdin. Requests that arrive while the dialog is open
-- come up in the next one.
local M = {}
local log = hs.logger.new("opApprove", "info")
M.host = "mac-mini-tailscale"
M.grace = 1.5 -- seconds a fresh dialog ignores clicks and keys

local dir = os.getenv("HOME") .. "/.local/state/op-approve"
local file = dir .. "/request"
local open = false

local function decide(ids, password)
  local args = { "op-approve", password and "--yes" or "--deny" }
  for id in ids:gmatch("%S+") do table.insert(args, id) end
  require("opUnlock").sshWithInput(args, (password or "") .. "\n", function(code, out, err)
    local msg = (out ~= "" and out or err):gsub("%s+$", "")
    hs.alert.show("mini: " .. msg, code == 0 and 2 or 6)
    if code ~= 0 then log.e(msg) end
  end)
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
    local button, password
    repeat -- an answer within the grace period is a stray keystroke from typing: ask again
      hs.application.launchOrFocus("Hammerspoon")
      local shown = hs.timer.secondsSinceEpoch()
      button, password = hs.dialog.textPrompt("Approve 1Password changes on the mini?",
        body .. "\nAccount password, then Enter, approves all of these.", "", "Approve", "Deny", true)
    until hs.timer.secondsSinceEpoch() - shown >= M.grace and (button ~= "Approve" or password ~= "")
    open = false
    decide(ids, button == "Approve" and password or nil)
    show() -- a batch that arrived meanwhile
  end)
end

hs.fs.mkdir(dir)
M.watcher = hs.pathwatcher.new(dir, show):start()
return M
