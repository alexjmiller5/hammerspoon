# hammerspoon

My [Hammerspoon](https://www.hammerspoon.org/) configuration: app launchers,
context-aware per-app hotkeys, window management, and Chrome tab control,
organized around a runtime **profile system** so one repo serves machines with
different roles.

## Install

```sh
git clone https://github.com/alexjmiller5/hammerspoon ~/.hammerspoon
echo personal > ~/.config/hammerspoon-profile   # or: work
brew install --cask hammerspoon
```

Launch Hammerspoon, grant Accessibility, and reload after changes with
`hs -c "hs.reload()"` (install the CLI once via `hs.ipc.cliInstall()` in the
Hammerspoon console).

## Profiles

The base config (`init.lua` + top-level modules) loads everywhere; then
`profiles/<name>/` extends it. The active profile is chosen per machine by
`~/.config/hammerspoon-profile` (one line: `personal` or `work`; defaults to
`personal`) - the repo itself carries no machine identity.

- **personal** - native apps + Chrome PWAs
- **work** - drives a tab group in the Island browser (Gmail/Calendar/Tasks/
  Drive/Jira/Slack/Gemini/YouTube web) via in-process AppleScript;
  machine/company-specific values come from
  `~/.config/hammerspoon/work-local.lua`, never from the repo

Each profile names its browser in `appBundleIds.browser`: Chrome on personal,
Island on work (any Chromium browser that keeps Chrome's AppleScript
dictionary works; override it in the machine-local file). Option+B opens a
new window in it and Option+I an incognito one; Option+Shift+B/I search the
clipboard there. Both profiles use Option+A for Apple Notes. On work,
Option+G and Option+Y jump to the Gemini and YouTube tabs; personal leaves
Option+G unbound. Work Cmd+\ toggles Notes folders through its native View menu.
Option+Shift+W opens the Downloads folder in Finder on both.
Cmd+\, Cmd+D and Cmd+Shift+D work in both Chrome and Island.
Cmd+T opens a tab in the active tab's group using Tab > New Tab Below
(or New Tab to the Right with horizontal tabs). Ungrouped tabs keep File >
New Tab, including its normal end-of-strip placement. This shared binding
runs in both Hammerspoon profiles. It reads only the active tab's title/URL
and the native window's group announcement, without scanning tabs or groups.
If the group indicator or menu is unavailable, it uses normal New Tab.
English browser menus and native group announcements are required for group
retention. Other applications retain their own Cmd+T.

The app hotkey watcher initializes its current-app state before listening for
focus changes, so a reload in Herdr cannot leave its Cmd+T enabled in Chrome.
Check with `scripts/test-chromium-new-tab.lua` and
`scripts/test-app-hotkey-scope.lua` through `hs -c`.

Work Cmd+Shift+R clicks Gmail's visible, enabled Refresh control to fetch
mail without reloading the page. Other sites retain the browser shortcut.
If Gmail's control is unavailable, an alert appears instead of reloading.

The work profile uses Cmd+Shift+\ for site panels in Docs, Confluence, and
Slack. In Gmail, U clicks a visible Undo notification; it types normally in
text fields, when the page lacks focus, or when no Undo is available.

Cmd+Shift+\ toggles Verdict review controls through their supported button
in personal Chrome/Island and the configured work browser. It leaves inputs
and unrelated pages alone. The browser needs Allow JavaScript from Apple Events.

## Optional dependencies

File-backed actions report missing dependencies or execution failures:
Raycast (clipboard/emoji/file search). The work browser's View > Developer >
"Allow JavaScript from Apple Events" is needed for the work profile's in-page
JS hotkeys.

## Hyper key (Caps Lock)

Hyper (`Cmd+Alt+Ctrl+Shift` in the definitions) needs no remapping app. Caps
Lock is mapped to F19 at the HID level, and `hyperKey.lua` holds every Hyper
binding in a hotkey modal while F19 is down; a quick tap still toggles Caps
Lock. Window placement (Hyper+Up/Left/Right/Down and the corners) is shared by
every profile, so a machine only needs the key itself:

1. Map Caps Lock to F19, now and at every login (hidutil mappings do not
   survive a reboot):
   ```sh
   hidutil property --matching '{"PrimaryUsagePage":1,"PrimaryUsage":6}' \
     --set '{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":30064771129,"HIDKeyboardModifierMappingDst":30064771182}]}'
   ```
   The Nix-managed machines declare this through nix-config's exported
   `macos-hyper-key` module (`macos.hyperKey.enable = true`), which also
   installs the login job. Elsewhere, put the same command in a LaunchAgent.
2. Create the marker `~/.config/hammerspoon/native-hyper` (any content). With
   the marker, Hyper definitions bind inside the F19 modal; without it they
   bind as plain four-modifier hotkeys for a machine whose Hyper comes from
   another remapper. The Nix module writes the marker.
3. Remove any other Caps Lock remap (Karabiner, System Settings > Modifier
   Keys) and log out once: macOS caches its native modifier remap until the
   next login, so Caps keeps arriving as the old key until then.

Architecture, hotkey table format, and conventions: see [AGENTS.md](AGENTS.md).

## File-backed actions

Sounds, scripts, executables, and folders are checked when used. Charger audio
uses the current system output. Clipboard search passes literal text over stdin
and preserves Unicode and complete URLs. Optional local configuration can be
absent, while invalid existing configuration is reported.

On the personal profile, Hyper+C in Chrome sends Ctrl+Option+C, which toggles
comment mode on Verdict review pages. Hyper+T toggles the existing Tailscale connection
without changing its settings. A 30-second deadline bounds the whole toggle,
including the initial status query. Sign in to the native app first on each machine;
`HAMMERSPOON_TAILSCALE_BIN` can override the executable location.

In both profiles, Cmd+F7/F8/F9
control Spotify through its native AppleScript interface. Cmd with the
top-row previous/play/next media keys also works without Fn/Globe. Plain media
keys retain their normal system behavior.

Regression checks run through `hs -c` using `scripts/test-*.lua`; they substitute
UI and process effects so they do not operate on your current app. Run the
clipboard CLI tests with `python3 scripts/test-search-clipboard.py`.

## Screen Sharing placement (personal profile)

An optional rule pins one Screen Sharing session eight points below its current
display's usable top edge. Width, height, horizontal position, and focus are
preserved. Fullscreen, hidden windows, dialogs, and other sessions are excluded.

Select the session through Hammerspoon's installed interface: focus its window,
then run:

```sh
hs -c 'local w = hs.window.focusedWindow(); assert(w and w:application():bundleID() == "com.apple.ScreenSharing" and w:isStandard(), "Focus a Screen Sharing session first"); hs.settings.set("screenSharingPlacement.title", (w:title():gsub(" – .*", ""))); hs.reload()'
```

The setting belongs to Hammerspoon's local preferences, never the repo. The
rule is disabled when no title is configured. Disable it with
`hs -c 'hs.settings.clear("screenSharingPlacement.title"); hs.reload()'`.
On a replacement machine, grant Hammerspoon Accessibility, select the session
again, and reload. If the remote computer is renamed, reselect its session.

Direct Accessibility move/resize notifications trigger a 100 ms one-shot
debounce. During a mouse drag, correction waits for release. A window filter
discovers sessions; a display watcher handles monitor changes. No repeating
polling timer is used. A window too tall to clear the local Dock still needs
to be resized manually. Verify with `scripts/test-screen-sharing-placement.lua`.

Spotify hides itself whenever it loses application focus, using the native
Hide action so playback continues. Option+S launches or brings it back.
`SpotifyAutoHideWatcher` runs in both profiles; verify its event handling with
`scripts/test-spotify-auto-hide.lua` through the hs CLI.

## Herdr reconnect

Cmd+Shift+R in a marked Herdr Ghostty window opens a local Ghostty terminal
running `herdr machine reconnect` for the selected, enabled saved SSH machine.
The existing Herdr window and remote agents stay running. Approve native SSH
authentication if requested; open clients retry within 30 seconds. The recovery
terminal exits on success and shows errors until Return is pressed on failure.
The shortcut reports an error when no saved SSH machine is selected. Ordinary
Ghostty windows keep their normal shortcuts.

### Transient authentication tab observation

The work profile starts `profiles/work/transientTabs.lua`. This is observation
only: it has no operation to close, navigate or activate a tab. With no configured
rules it does not inspect the browser. It polls the configured work browser every
10 seconds when rules exist; it never launches that browser. Each scan has a
two-second AppleEvent timeout. JavaScript permission failures and browser error
pages remain unclassified. A screenshot of a refused localhost connection is
not proof of authentication success.

Rules are user state in `hs.settings`, outside the repo. Configure them through
the installed Hammerspoon CLI on the work machine (example values only):

```sh
hs -c 'require("profiles.work.transientTabs").configure({{id="example-cli",host="localhost",pathPrefix="/",contains={"Signed in to Example CLI", "You can close this window"}}})'
hs -c 'print(hs.inspect(require("profiles.work.transientTabs").observations))'
hs -c 'print(require("profiles.work.transientTabs").unavailableTabs)'
hs -c 'require("profiles.work.transientTabs").configure({})'
```

`host` is an exact lowercase hostname; ports and query values are ignored.
Choose `path` for an exact pathname or `pathPrefix` for a pathname prefix,
never both. Query and fragment values are ignored when matching. Existing
prefix rules keep their behavior. Every literal phrase in `contains` must
appear in rendered body text after loading finishes for a `success` observation.
An empty phrase list or a missing phrase yields only `candidate`, never success.
There are no built-in site rules. Store company-specific rules through this
interface, never in source, fixtures or screenshots committed to the repository.
Only window ID, tab ID, rule ID and status leave the classifier. Logs suppress
unchanged observations and exclude URLs, callback tokens and body text.

Run `bun scripts/test-transient-tabs.mjs` for the classifier and
`scripts/test-transient-tabs.lua <config-dir>` under plain Lua or Hammerspoon
for settings/lifecycle/redaction. `scripts/test-shared-spotify-notes.lua` checks
work-only startup. Pass `--compile` as the second argument to the Lua test
on a Mac with Chrome installed to compile the actual AppleScript envelope
without executing it. Actual Island automation/JavaScript permissions and live
work-host observation need verification on that host before any closing feature
is considered.
