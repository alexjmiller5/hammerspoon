# AGENTS.md

This file provides guidance to coding agents when working with code in this repository.

## Overview

This is a Hammerspoon configuration for macOS automation. Hammerspoon is a Lua-based automation tool that provides system-level control over windows, hotkeys, applications, and events.

## Reloading Configuration

After making changes, reload Hammerspoon config:
- Press `Hyper + H` (Cmd+Alt+Ctrl+Shift+H)
- Or press `Cmd+R` when Hammerspoon console is focused
- Or run `hs -c "hs.reload()"` from terminal

Ad-hoc `hs -c` chunks: keep `hs.timer` objects in globals (locals are GC'd
before they fire) and wrap calls in `pcall` (an uncaught error hangs the CLI
instead of printing). An `hs -c` sent while Hammerspoon is (re)starting can
wait forever; never kill a client mid-command (Hammerspoon keeps printing to
its dead port and the IPC wedges) - restart Hammerspoon to recover.

## Architecture

### Module Structure

```
init.lua                 # Entry point - loads modules, binds hotkeys, starts watchers
├── constants.lua        # Shared constants (bundle IDs, paths, hyperKeyMods)
├── helperFunctions.lua  # Utility functions for hotkey binding and app control
├── watcherFunctions.lua # Event watcher factories (app activation, mouse events)
├── globalHotkeys.lua    # System-wide hotkey definitions
├── windowManagement.lua # Native menu placement, geometry, resizing and Spaces navigation
├── appBasedHotkeys.lua  # Context-aware hotkeys (active only in specific apps)
├── scripts/             # Shell scripts invoked by hotkeys
├── Spoons/              # Vendored spoons, ALL committed (installed software
│                        # lives in the repo)
├── opUnlock.lua         # Secure prompt that unlocks 1Password on the mini (the mini's op-unlock request
│                        # drops a file it watches); one prompt at a time - test scripts/test-op-unlock.lua
│                        # runs under plain lua or hs
├── activeProfile.lua    # Reads ~/.config/hammerspoon-profile, resolves the active profile
└── profiles/            # Machine-role profiles (selected at runtime, default: personal)
    ├── personal/        # init.lua, constants.lua, globalHotkeys.lua,
    │                    # appBasedHotkeys.lua, watcherFunctions.lua, scripts/,
    │                    # otp.lua (Cmd+Shift+O: types the latest 2FA code from
    │                    # Messages - reads chat.db via hs.sqlite3, so
    │                    # Hammerspoon needs Full Disk Access), otpMail.lua
    │                    # (Alt+Shift+O: copies and types a code from the last 60 seconds of Gmail via the gog CLI -
    │                    # 1Password-backed, so it prompts Touch ID)
    └── work/            # same shape (+ browser.lua). Targets TABS in the
                         # work browser (appBundleIds.browser, Island by
                         # default; one always-alive tab group: Gmail/
                         # Calendar/Tasks/Drive/Jira/Slack/Gemini/YouTube
                         # web), not PWAs, via in-process AppleScript
                         # addressed by bundle ID
                         # (hs.osascript - never shell out per keypress; a
                         # spawned chrome-cli/osascript cost seconds, this
                         # costs ~100ms).
                         # Company-specific URLs/paths never live in this
                         # public repo - they come from the machine-local
                         # override file ~/.config/hammerspoon/work-local.lua
                         # (see profiles/work/constants.lua for its shape)
```

Remote create, restore, split and pane shortcuts run through
`herdrConnection.lua`: asynchronous read-only app/Core CLI preflight without
Python startup per key. Restore reads the durable local archive, resolves its
stable machine ID against the current catalog, probes that machine and rechecks
the archive entry before dispatching the unchanged native restore action.
The 1.5-second outer deadline allows one check at a time, with no queued action
or late-response replay. Remote checks revalidate selection before dispatch.
Failed checks show a short alert. Local tab navigation and reconnect bypass
the guard. Run `lua scripts/test-herdr-connection.lua .` for the actual create/
restore bindings, offline, timeout, malformed responses and late callbacks.

Native Herdr hotkeys dispatch installed binaries directly from the per-user Nix
profile, without login shells. The custom compact bar handles global next/previous
and close commands in process; other layouts fall back to the native CLI helpers.
Close skips the redundant connection probe: its native helper captures the exact
sessions, durably saves them and revalidates their identities before closing.
Close failures remain visible and restore uses the durable native archive.
`scripts/test-herdr-navigation.lua` verifies dispatch and fallback without focus changes.

### Key Patterns

**Charger sound**: The personal profile plays `assets/mario-waow.mp3` when
power changes from battery to AC. Resolve bundled assets through
`hs.configdir` so playback does not depend on external folders or iCloud.

**File access**: Validate files and directories at the point of use with
`helpers.requirePath`; launch external commands with `helpers.runTask` and
separate argv. Missing dependencies and failed processes produce a concise
alert without logging subprocess output. Audio uses the current system output
unless an explicit device is supplied. Optional profile files may be absent;
existing invalid files produce an error and fall back safely. Native named
image resources are not filesystem paths. The Dock lookup remains a short
synchronous `defaults export` so its live preferences are read through cfprefsd.

Use `alt`, `option`, or `⌥` for the Option modifier. `opt` is silently ignored
by the installed Hammerspoon API and must not be used in definitions.

**Personal actions**: Hyper+B is global, including while Chrome is focused
with no windows. It focuses a Chrome window on the current Space, or creates
one when none exists. Cmd+Shift+S queues its current tab URL in
Receptor through its background deep link and shows a brief centered
"Queued in Receptor" alert once the handoff succeeds; failed URL reads and
process launches report errors instead. Hyper+C in Chrome sends Ctrl+Option+C
(Verdict pages toggle comment mode on it; a page never sees Hyper, which is
a Hammerspoon modal). Hyper+T toggles an already enrolled
Tailscale connection. Cmd+F7/F8/F9 control Spotify directly in both profiles. The shared
`SpotifyMediaKeyWatcher` also handles Cmd with the
physical previous/play/next media keys, so Fn is unnecessary in media-key
mode. Plain media keys pass through. Claimed presses consume their repeats
and releases to prevent a second system action. Check with
`scripts/test-spotify-media-keys.lua` using native unposted events.

**Hotkey Definition Format**: All hotkeys use a consistent table structure. Each hotkey module has a local `actions` table (action functions) and an exported `M.definitions` list (keybinding specs):
```lua
-- Global hotkey
{ mods = { "alt" }, key = "t", action = actions.launchGhostty }

-- App-based hotkey (active only in listed apps)
{ mods = { "cmd" }, key = "\\", action = actions.toggleSidebar, only = { bundleID } }

-- App-based hotkey (active everywhere except listed apps)
{ mods = { "cmd" }, key = "b", action = actions.focusChrome, except = { bundleID } }
```

**Global vs App-Based Hotkeys**:
- Global hotkeys (globalHotkeys.lua): Always active, bound via `hs.hotkey.bind()`
- App-based hotkeys (appBasedHotkeys.lua): Use `only` or `except` bundle ID lists. `only` hotkeys are enabled when that app is frontmost; `except` hotkeys are enabled everywhere except those apps. The `AppBasedHotkeyRegistry` (a global table) tracks these, and an `hs.application.watcher` swaps enabled/disabled state on app focus changes.

**Pass-through pattern**: When an app-based hotkey needs to temporarily let the original keystroke through (e.g. the work profile's `passThrough` re-sends the very keystroke that triggered it, which would otherwise re-trigger itself), use `helperFunctions.disableHotkeysForApp()` before sending the keystroke, then `enableHotkeysForApp()` in a `hs.timer.doAfter()` callback.

**Profile System**: `profiles/<name>/` dirs extend the base config; the active one is chosen at runtime by `activeProfile.lua`, which reads `~/.config/hammerspoon-profile` (one line: `personal` or `work` - written per machine by nix-config; defaults to `personal` if absent). The selected `profiles/<name>/init.lua` loads after the main init and adds hotkeys to the same global `AppBasedHotkeyRegistry`, via `pcall` so a broken profile doesn't crash the config. Main-config modules that need the active profile's constants use `require("activeProfile").require("constants")`. Everything the main `init.lua` starts before the profile loads - the app-based hotkey watcher, the "Text Copied" badge, Ghostty Command-click, the windowless app reaper, Herdr shortcuts and Hyper - runs in every profile; a profile only adds to it.

**Shared launchers**: Option+H launches or focuses the native Herdr app.
Option+T retains Ghostty. Check the Herdr binding with
`scripts/test-herdr-launcher.lua`. Option+A opens Apple Notes. Option+B (new window),
Option+I (incognito) and Option+Shift+B/I (clipboard search) run the active
profile's `appBundleIds.browser` - Chrome on personal, Island on work - with
Chromium's `--new-window`/`--incognito` switches; `helpers.appExecutable`
finds the binary from the bundle ID. Option+G and Option+Y jump to the Gemini
and YouTube tabs only in the work profile (personal leaves Option+G unbound).
Work Hyper+B launches or focuses `appBundleIds.browser` (Island by default)
through `hs.application.launchOrFocusByBundleID`; it does not request a new
window or select a tab. It uses the shared `constants.hyperKeyMods` object
so native Hyper routing works. Verify with `scripts/test-work-hotkeys.lua`.
Option+Shift+W opens `paths.downloadsFolder` in Finder on both profiles.
The shared Chromium hotkeys (Cmd+\ sidebar, Cmd+D, Cmd+Shift+D DevTools,
Cmd+Alt+Shift+[) are scoped to both Chrome and Island. Cmd+\ picks View >
Collapse/Expand Vertical Tabs from the menu bar (menu items over AX buttons:
names are stable and the call needs no window); `scripts/test-chrome-vertical-tabs.lua`.

Work Cmd+Shift+R clicks Gmail's visible, enabled Refresh control to fetch
mail without reloading the page. Other sites retain the browser shortcut.
If Gmail's control is unavailable, an alert appears instead of reloading.

**Verdict sidebar**: Cmd+Shift+\ uses the shared in-process JavaScript helper
to click button#vd-pane-toggle[data-action="toggle-review-controls"] on a
Verdict review page. Older installed pages use only their original header
button.vd-pane-toggle with no ID/action, type=button, matching controlled body
and exact Collapse/Expand review controls label; ambiguous targets stay untouched. Personal Chrome/Island and the configured work browser
share the method; the work dispatcher retains its existing site actions.
Inputs, an unfocused page, hidden/disabled/missing controls and non-Verdict
pages never click a review control. No answers, comments or submission are
changed. The browser needs Allow JavaScript from Apple Events. Check with
scripts/test-verdict-sidebar.lua and bun scripts/test-verdict-sidebar-js.mjs;
real browser/key round-trip acceptance is separate from those isolated tests.

**Work web hotkeys**: Cmd+Shift+\ toggles the active site's panel in Docs,
Confluence, or Slack. Slack's web button owns its toggle; sending Cmd+Shift+D
would collide with browser hotkeys. Unmodified U clicks Gmail's visible Undo
notification only while the page has focus and no editor/search field does.
Otherwise U passes through. Test dispatch and personal-profile compatibility
with `scripts/test-work-hotkeys.lua` through the hs CLI. Run
`bun scripts/test-work-web-hotkeys.mjs <page-CDP-WebSocket-URL>` against a
disposable `about:blank` tab for the browser DOM checks.

**Copy confirmation**: The shared `CopyConfirmationWatcher` shows a half-second
fading "Text Copied" badge at the focused screen's bottom-right corner for
nonempty text clipboard updates while Ghostty is frontmost. It never displays
or stores the copied text. This detects clipboard
changes, including copies from programs inside Ghostty, rather than their source.
Run its behavior check with
`hs -c 'print(pcall(dofile, hs.configdir .. "/scripts/test-copy-confirmation.lua"))'`.

**Windowless app reaper**: `WindowlessAppReaper` quits any app that shows a Dock
icon while running (`app:kind() == 1`), is not pinned to the Dock, and has no
windows - Preview and Shortcuts otherwise sit in the Dock forever after their
last window closes. It is an `hs.application.watcher` with no timer of its own:
every `deactivated` event schedules one check 1s later.

- **The check looks at every running app, not just the one focus left.** An app
  can lose its last window while already in the background, and no switch away
  from it will ever follow.
- **The 1s delay is what makes it correct, not just polite.** Window counts are
  not trustworthy at the instant focus leaves - LibreOffice still reports phantom
  windows then - so nothing is judged on window count until the delay is up.
- **An app that launched in the last 15s is deferred, not skipped**; its check is
  rescheduled for when the grace expires, because nothing else will come back to
  look at it.
- **Nothing happens without a focus switch.** An app that goes windowless while
  you keep using it is reaped the moment you switch away, which is also the first
  moment its stale Dock tile is in your way.

Pinned apps come from the live Dock prefs (`defaults export com.apple.dock`,
which reads through cfprefsd, so a tile pinned seconds ago already counts). That
subprocess costs ~25ms, so it is read only once an app has proven windowless -
an ordinary switch between apps with windows never pays for it - and a failed
read aborts rather than being treated as "nothing is pinned". Menu-bar-only
agents never reach `kind == 1`, so they are never candidates; Finder and
Hammerspoon are explicitly exempt. It quits with `app:kill()` (Quit AppleEvent,
save prompts intact). Run its behavior check with
`hs -c 'print(pcall(dofile, hs.configdir .. "/scripts/test-windowless-app-reaper.lua"))'`.

**Native Herdr close/restore**: Cmd+W snapshots exact registered agent
identities and split topology before ending a native tab. Cmd+Shift+T restores
it through `herdr-native reopen`. Unknown identities leave the tab open;
errors appear as alerts. Automatic titles refresh on core events and app
activation, preserve manual labels, and do not depend on the layout.

**Native Herdr navigation**: Cmd+Shift+[/] runs the Nix-installed
`herdr-navigate previous/next`, only while `dev.herdr.app` is frontmost.
It traverses every open tab, including shells, in machine/space/tab order,
wraps at the ends, and skips settled tabs. It uses app IDs from `herdr-app ls`
and does not depend on a layout's agent order. Check with
`scripts/test-herdr-navigation.lua`.

**Herdr shortcuts**: `herdrHotkeys.lua` gives Herdr the macOS shortcuts
(Cmd+T, Cmd+Shift+[/], Cmd+1..9, splits, sidebar, detach, ...) by typing its
ctrl+b prefix plus the matching key. Ghostty's own key table could do this, but
an active key table paints an indicator pill Ghostty has no option to hide.

- **Scoped per window, not per app.** The hotkeys are enabled only while a
  marked window is focused, so ordinary Ghostty windows keep Cmd+T, Cmd+W and
  the rest of their native shortcuts.
- **`herdr-window` claims its window with a sentinel file**
  (`$XDG_STATE_HOME/herdr-window/pending`, consumed by the `windowCreated`
  subscription) rather than an `hs -c` call, so opening a terminal never waits
  on - or fails with - the IPC port. A sentinel older than 30s is ignored.
- **Marked ids persist in `hs.settings`** and are pruned at load; a window
  closed while Hammerspoon was off can leave a stale id, which only matters if
  macOS hands that id to a new Ghostty window.
- **Adopt a herdr window that predates the marks** (or one opened another way)
  by focusing it and running
  `hs -c 'require("herdrHotkeys").markFocusedWindow()'`.
- **The prefix keys it types are pinned in nix-config's `home/herdr.nix`**, so
  a changed Herdr default cannot silently move a shortcut; `herdr config check`
  validates the pairs. Change one side, change the other.

Run its behavior check with
`hs -c 'print(pcall(dofile, hs.configdir .. "/scripts/test-herdr-hotkeys.lua"))'`.

**Ghostty links**: `GhosttyCommandClickWatcher` translates Command-only left-click and hover
events to Control in marked Herdr windows, where Herdr owns labeled links.
Other Ghostty windows add Shift for native link opening. Keyboard events
and other modifier combinations pass through.
Run `scripts/test-ghostty-command-click.lua` through the hs CLI.

### Chromium New Tabs

Shared Cmd+T calls `helperFunctions.newChromiumTab` in Chrome and Island in
both profiles. A single in-process AppleScript reads the active tab title
(or its URL when untitled). The native focused-window title adds the group
announcement; strip the page title before testing that suffix so page text
cannot impersonate it. Do not match user-defined group names or enumerate
tabs/groups per keypress. A grouped tab selects Tab > New Tab Below or New
Tab to the Right. Ungrouped/unknown state and unavailable group commands
select File > New Tab. Both menus and group announcements currently use
English labels. `scripts/test-chromium-new-tab.lua` checks routing and fallback.

The app watcher owns both initial activation and the previous bundle ID.
Do not enable initial app bindings separately in init.lua: that loses the
previous app on the first activation event and leaks Herdr shortcuts.
`scripts/test-app-hotkey-scope.lua` reproduces reload-in-Herdr then Chrome.

### Adding New Hotkeys

1. **Global hotkey**: Add action function to `actions` table in `globalHotkeys.lua`, then add definition to `M.definitions`
2. **App-specific hotkey**: Add action to `actions` table in `appBasedHotkeys.lua`, then add to `M.definitions` with `only` or `except` containing bundle IDs from `constants.appBundleIds`
3. **Profile-specific**: Same pattern in `profiles/<name>/globalHotkeys.lua` or `profiles/<name>/appBasedHotkeys.lua`, using that profile's `constants` for profile-only bundle IDs
4. **New bundle ID**: Add to `constants.appBundleIds` (shared) or `profiles/<name>/constants.appBundleIds` (profile-only)

**Whenever a hotkey is added, changed, or removed here, mirror it in the
life-data `hotkeys` table** (see the `life` skill). That table documents every
binding; update its corresponding row along with the Lua configuration.

### Hyper Key

The "Hyper" modifier (`Cmd+Alt+Ctrl+Shift`) is defined in
`constants.hyperKeyMods`. Nix's exported `macos-hyper-key` module maps Caps
Lock to F19 with hidutil and creates `~/.config/hammerspoon/native-hyper`.
When that marker exists, `helperFunctions.bindGlobalHotkeys` routes every
definition whose `mods` is `constants.hyperKeyMods` into `hyperKey.lua`,
which holds them as bare-key bindings in an `hs.hotkey.modal` entered while
F19 is down and exited on release. A bare key carries no modifier, so Hyper
chords cannot collide with system shortcuts (Ctrl+Up is Mission Control) or
app shortcuts. Injecting modifier flags from an event tap cannot work here:
Carbon hotkeys (`hs.hotkey`) match in the window server before Hammerspoon's
taps see the event. A quick unused tap toggles Caps Lock; a chord or long
hold does not. Without the marker (a profile whose Hyper comes from another
remapper) the definitions bind as ordinary four-modifier hotkeys.

macOS applies its native modifier remap (System Settings > Modifier Keys,
stored per keyboard as `com.apple.keyboard.modifiermapping.<vid>-<pid>-0`;
the built-in keyboard is `0-0-0`) BEFORE hidutil's key map, and caches it
until the next login: after any change to that preference or to what Caps
maps to, `hidutil --get` shows the new map while presses still arrive as the
old key until a logout or restart. Check what actually arrives with a
temporary `hs.eventtap` logging `flagsChanged`/`keyDown` keycodes.

Secure Input hides key events from Hammerspoon, so Hyper is unavailable
there. It requires Hammerspoon's Accessibility grant and does not operate
before login. `scripts/test-hyper-key.lua` fakes `hs.hotkey`; posted
synthetic events never reach `hs.hotkey`, so the only real check is a
physical Caps chord.

The personal `ProfileAppInputRemapWatcher` prepends Cmd+K to Mail Escape and
adds Shift to WhatsApp Cmd+U. It preserves optional modifiers, ignores its
own generated Escape, and passes unrelated typing through. Verify with
`scripts/test-app-input-remaps.lua`.

### Screen Sharing Placement

The personal profile starts `ProfileScreenSharingPlacement` from
`profiles/personal/screenSharingPlacement.lua` when the local Hammerspoon
setting `screenSharingPlacement.title` names a session. Select or clear it
through the hs CLI as documented in README.md; titles are user state, never
source literals. Exact titles and status suffixes introduced by ` – ` match.

A window filter discovers visible, standard session windows on the current
Space. Per-window Accessibility watchers handle raw move/resize notifications
because window-filter movement events have a built-in 500 ms debounce.
Corrections use a 100 ms one-shot timer, defer while the left mouse button is
held, and use a temporary mouse-up tap that passes the event through. Position
only is changed to the current usable screen top plus eight points.
Destroyed/rejected windows release observers and timers; `:stop()` stops
the controller. Actual placement results suppress loops if an app clamps or
refuses a move. Fullscreen, hidden windows, dialogs and other sessions stay
untouched. Check `scripts/test-screen-sharing-placement.lua` through hs.

### Window Management

`windowManagement.lua` owns window controls for both profiles. Placement tries
native Window menu items, then uses Hammerspoon geometry for halves, quarters,
and maximize. Geometry placement and resizing use Hammerspoon's default
animation, matching Cmd+Shift+/ centering. Resize changes both dimensions in 5% screen increments, centered
and bounded by the usable screen. Native Control-arrow handles adjacent Spaces;
generated arrow events include the Function flag, matching macOS defaults.
Nix's exported `macos-window-management` module declares those native shortcuts.

Finder keeps its native Cmd+Plus/Minus icon sizing and Cmd+Shift+Period hidden
files toggle. Window resize bindings and the work profile's right-placement
alias are disabled in Finder. Verify those exclusions with
`scripts/test-finder-shortcuts.lua`.

The same interface is available through the installed CLI:
`hs -c 'require("windowManagement").place("left")'` or
`hs -c 'require("windowManagement").resize(0.05)'`.
Run `scripts/test-window-management.lua` through the hs CLI for isolated tests.

**Contacts**: Cmd+E selects its native Edit > Edit Card menu. Cmd+S remains
the native save shortcut. The edit alias is scoped to Contacts and never
launches it. Verify with `scripts/test-contacts-hotkey.lua`.

## External Dependencies

- **Raycast**: Profile uses Raycast deep links for clipboard history, emoji search, file search, bluetooth management
- **Full Disk Access** (personal profile only): the OTP hotkey reads `~/Library/Messages/chat.db` in-process; without the grant it logs an error and does nothing
- **Chrome** (personal) / **Island** (work): each profile's `appBundleIds.browser`; the personal profile also uses Chrome PWAs (identified by `com.google.Chrome.app.*` bundle IDs)
- **"Allow JavaScript from Apple Events"** (work profile only): the work profile's in-page JS hotkeys (`browser.js`) require the work browser's View > Developer > "Allow JavaScript from Apple Events"; no external binaries needed
- **hs CLI**: Enabled via `require("hs.ipc")` for terminal commands like `hs -c "..."`

Spotify hides itself whenever it loses application focus, using the native
Hide action so playback continues. Option+S launches or brings it back.
`SpotifyAutoHideWatcher` runs in both profiles; verify its event handling with
`scripts/test-spotify-auto-hide.lua` through the hs CLI.

### Herdr Recovery

`herdrHotkeys.lua` binds Cmd+Shift+R only in marked Herdr windows. Recovery
reads the local installed Herdr catalog and opens a separate local Ghostty
terminal for native `machine reconnect` against its selected enabled machine.
Never send recovery into a remote pane or restart a server. No machine IDs or
SSH targets belong in source. Check with `scripts/test-herdr-hotkeys.lua`.

Native Herdr Cmd+[/] cycles panes across split directions; Cmd+Shift+R reconnects the selected remote machine through herdr-native.

Work Notes Cmd+\ selects View > Show Folders or Hide Folders through the shared
menu helper. It is scoped only to Notes; unavailable menus report an error.
`scripts/test-shared-spotify-notes.lua <config-dir>` runs under plain Lua and
checks both profile initializers, single media dispatch and Notes menu routing.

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
