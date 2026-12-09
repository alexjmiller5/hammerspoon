local M = {}

M.profileName = "Personal"

local home = os.getenv("HOME")

local configDir = os.getenv("XDG_CONFIG_HOME") or (home .. "/.config")
local irisOrigin = io.open(configDir .. "/hammerspoon/iris-sidebar-origin", "r")
if irisOrigin then
  local line = irisOrigin:read("*l")
  M.irisSidebarOrigin = line and line:match("^https://[^/%?#%s]+$")
  irisOrigin:close()
end

-- Application Bundle IDs
M.appBundleIds = {
  browser        = "com.google.Chrome",
  googleMaps     = "com.google.Chrome.app.mnhkaebcjjhencmpkapnbdaogjamfbcj",
  t3Chat         = "com.google.Chrome.app.dbocekhhejgjkfgihlgonbpbikbcbdbd",
  youtube        = "com.google.Chrome.app.agimnkijcaahngcdmfeangaknmldooml",
  legcord        = "app.legcord.Legcord",
  mail           = "com.apple.mail",
  messages       = "com.apple.MobileSMS",
  iris           = "com.alexmiller.iris.desktop",
  notion         = "notion.id",
  notionCalendar = "com.cron.electron",
  photos         = "com.apple.Photos",
  whatsapp       = "net.whatsapp.WhatsApp",
  onePassword    = "com.1password.1password",
  texts          = "com.kishanbagaria.jack",
  telegram       = "ru.keepcoder.Telegram"

}

M.paths = {
  desktopFolder          = home .. "/Desktop",
  documentsFolder        = home .. "/Documents",
  downloadsFolder        = home .. "/Downloads",
  applicationsFolder     = "/Applications",
  marioWaowAudioFilePath = hs.configdir .. "/assets/mario-waow.mp3"
}

return M
