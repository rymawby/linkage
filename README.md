# Linkage

[![Certified Shovelware](https://justin.searls.co/img/shovelware.svg)](https://justin.searls.co/shovelware/)

A small macOS menu-bar utility that turns anything you can point at — a
file in Finder, a tab in your browser, an email in Outlook, a note in
Obsidian — into a `linkage://` URL you can paste anywhere. Click the URL
later and the original target reopens in its native app.

Two configurable global hotkeys, a Spotlight-style fuzzy-search history
panel, a plugin architecture so new apps can be wired in, and an HTTP-style
URL scheme for scripting and automation.

---

## Features

- Menu-bar app, no Dock icon.
- Two configurable global hotkeys: open the action chooser, or open the
  history browser.
- Pluggable capture: built-in plugins for Finder, web browsers (Safari,
  Chrome, Arc, Edge, Brave), Microsoft Outlook (classic and New), and
  Obsidian.
- Six actions per entry: copy linkage link, copy markdown link, copy
  containing folder linkage link, copy file, **loop** to a previously
  copied linkage link (bi-directional connection), and **Send to Crow
  Inbox** through Crow's `crow://add-card` pipeline.
- Fuzzy-searchable history panel with `⌘`-held inline shortcuts and a
  badge showing how many other entries each one is looped to.
- Files tracked across moves via macOS bookmarks. URLs and emails are
  stored as stable references with their own UUIDs.
- `linkage://` URL scheme for automation: `capture`, `store`, `open`,
  `history`.
- Floating HUD toast on every copy (no system notification permission
  needed).
- Optional Launch at Login via `SMAppService`.
- Pure Apple frameworks. Zero third-party dependencies.

## Install

Pre-built `.app` releases aren't published yet. Build from source:

Requirements: macOS 13 (Ventura) or later, Xcode 15 or later.

```sh
git clone <this-repo>
cd linkage
open Linkage.xcodeproj
```

Pick the `Linkage` scheme, choose **My Mac**, then `⌘R`.

Command-line build:

```sh
xcodebuild -project Linkage.xcodeproj -scheme Linkage -configuration Release build
```

The built `.app` lands in Xcode's DerivedData
(`~/Library/Developer/Xcode/DerivedData/Linkage-*/Build/Products/Release/Linkage.app`).
Drag it to `/Applications`, launch once, then enable **Launch at login**
from Preferences.

### Permissions on first run

The first time Linkage tries to read another app's state, macOS prompts
for permission. Each prompt is a one-time click in
**System Settings → Privacy & Security**.

| Source app | Permission Linkage asks for | Category |
|-----------|-----------------------------|----------|
| Finder | "Linkage controls Finder" | Automation |
| Microsoft Outlook (classic) | "Linkage controls Microsoft Outlook" | Automation |
| Safari / Chrome / Arc / Edge / Brave | "Linkage controls _Browser_" | Automation |
| Obsidian | "Linkage controls System Events" (window-title read) | Automation |

No Accessibility permission is required for normal use; the Obsidian
plugin's Accessibility code path is only a fallback when Automation isn't
available.

## Hotkeys

| Hotkey | Default | What it does |
|--------|---------|--------------|
| Action | `⌘⇧C` | Capture the current selection from the frontmost app and show the action chooser |
| History | `⌘⇧L` | Open the history browser |

Both are configurable in **Preferences**. Click the recorder field, press
the new combination. `Esc` cancels. At least one modifier (`⌘`/`⇧`/`⌥`/`⌃`)
is required.

## Actions

When the action hotkey fires (or you click an entry in the history
browser), a chooser pops up with up to six numbered actions. Press the
number to fire, or click.

| # | Action | Applies to |
|---|--------|------------|
| 1 | Copy linkage link | All references |
| 2 | Copy markdown link | All references |
| 3 | Copy containing folder linkage link | Files (Finder) only |
| 4 | Copy file | Files (Finder) only |
| 5 | Loop to copied link | All references — see [Loops](#loops) below |
| 6 | Send to Crow Inbox | All references — sends the title, `linkage://open` UUID and origin to Crow; repeating the same entry is idempotent |

Markdown link format: `[<title>](linkage://open?id=<uuid>)`.

**Send to Crow Inbox** opens `crow://add-card` with the entry title, origin
`Linkage`, the existing `linkage://open?id=<uuid>` reference and a stable
request id. Crow must be installed and registered for the `crow` scheme. The
Linkage history entry keeps its UUID, so the captured card points back to the
same reference.

The title comes from each plugin: filename for files, page title for web
URLs, subject for emails, note name for Obsidian.

## History browser

Opens with the history hotkey or **Show History...** from the status bar
menu.

- **Search field** at the top with fuzzy matching across title +
  subtitle. Autofocused.
- **`↑` / `↓`** to navigate, **`↩`** to open the chooser menu, **`Esc`**
  to close.
- **`⌘C`** copies the linkage link for the highlighted row directly,
  bypassing the chooser.
- **Hold `⌘`** to reveal numbered shortcut badges on the highlighted row
  and in the footer. Press `⌘1`…`⌘6` to fire the matching action without
  going through the chooser. Unsupported actions don't appear.
- Entries are deduplicated by reference: re-copying the same target bumps
  the existing entry to the top of the list.
- Rows whose underlying file no longer exists render dimmed.

## Loops

A "loop" is a bi-directional connection between two history entries. From
either side, the chooser menu's **Linked:** section surfaces the other
and one click jumps you there.

### Creating a loop

1. Capture **item A** (Finder file, browser tab, Outlook email, Obsidian
   note) with the action hotkey. Pick **1. Copy linkage link** — the
   clipboard now holds `linkage://open?id=...`.
2. Capture **item B**. Pick **5. Loop to copied link** (or just press
   `5`). A toast confirms: `Looped B ↔ A`.

You can also loop from the history browser: highlight an entry, press
`⌘5`.

### What you get

- A `🔗 N` badge in the history browser shows how many entries each one
  is looped to.
- The chooser menu has a **Linked:** section listing each looped
  counterpart with its app/file icon. Click any of them to open it.
- **Hold `⌘`** in the chooser while a linked item is visible: the
  `→ Title` row swaps inline for the numbered actions that apply to
  that linked entry, so you can act on it without opening it first.
- Loops are bi-directional: linking A to B automatically links B to A.
- Loops survive file moves: they reference entries by stable UUID, not
  paths.
- If two entries collapse during dedupe, their loop sets merge.
- Removing an entry severs its loops.

### Clipboard formats accepted by "Loop to copied link"

Any of these on the clipboard:

- `linkage://open?id=<uuid>` (raw)
- `[anything](linkage://open?id=<uuid>)` (markdown — useful after copying
  a markdown linkage link out of a note)
- Any blob of text that contains a linkage URL anywhere (regex match)

### Limitations

- No UI yet for removing a single loop without deleting the entry. Clear
  all history wipes loops; deleting an entry severs its loops.
- Path/url-form linkage URLs (`linkage://open?path=...`, `?url=...`) are
  not accepted as loop sources — only id-based linkage URLs reference a
  stored entry.
- Linkage can't auto-detect when you paste a markdown linkage link into
  Obsidian (or anywhere else). To create a loop, you must invoke the loop
  action explicitly.

## Plugin architecture

Each kind of thing Linkage knows how to capture, open, or display is
implemented by a `LinkagePlugin`. The protocol lives in
[Linkage/LinkagePlugin.swift](Linkage/LinkagePlugin.swift). Built-in
plugins:

| Plugin | id | Captures from | Stores |
|--------|----|---------------|--------|
| FinderPlugin | `finder` | Finder selection | POSIX path + macOS `bookmarkData` |
| URLPlugin | `url` | Frontmost browser tab (Safari, Chrome, Arc, Edge, Brave) | URL + page title |
| OutlookPlugin | `outlook` | Selected message in Microsoft Outlook (classic, via AppleScript) **or** copied "Copy Link" URL on the clipboard (New Outlook) | message id + subject + sender, or `https://outlook.office.com/...` URL |
| ObsidianPlugin | `obsidian` | Obsidian's focused window title via System Events Automation, with Accessibility and clipboard `obsidian://` URL fallbacks | `obsidian://` URL + vault + file path |

### Storage shape

Each entry in `LinkHistoryStore` is a `LinkHistoryEntry` with:

- `id: UUID` — stable identity used in linkage links
- `reference: TargetReference` — `pluginID: String` and `payload: [String: String]`
- `lastCopiedAt: Date`
- `linkedIDs: Set<UUID>` — loops (see [Loops](#loops))

The payload is opaque to the store; only the owning plugin reads it. New
plugins introduce new payload keys without touching the core.

### Adding a plugin

1. Create `Linkage/MyAppPlugin.swift` conforming to `LinkagePlugin`.
2. Implement at minimum:
   - `id` and `displayName`
   - `canHandle(_ reference:)` and `open(_ reference:completion:)` to open
     stored references of this kind
   - `metadata(for:)` so the browser can render rows
   - `dedupeKey(for:)` so the store can dedupe
   - `supportedActions(for:)` to declare which of the six actions apply
3. If your plugin captures from a specific frontmost app, also implement:
   - `capturePriority`
   - `canCapture(fromBundleID:)`
   - `captureSelection(completion:)`
4. Register it in `PluginRegistry.bootstrap()`:

   ```swift
   func bootstrap() {
       guard !didBootstrap else { return }
       didBootstrap = true
       register(FinderPlugin())
       register(OutlookPlugin())
       register(ObsidianPlugin())
       register(URLPlugin())
       register(MyAppPlugin())   // ← add here
   }
   ```
5. Add the file to `Linkage.xcodeproj/project.pbxproj` (PBXBuildFile,
   PBXFileReference, PBXGroup, PBXSourcesBuildPhase) — the existing
   entries are a copy-paste template.

The protocol has default implementations for the optional methods, so a
display-only plugin needs maybe 50 lines.

### Move tracking (Finder)

`FinderPlugin` stores macOS `bookmarkData` alongside the path. On every
read (browser open, link click, copy) the plugin re-resolves the
bookmark. If the file moved, the stored path is updated transparently
and existing linkage links keep working — they reference the entry's
`UUID`, not the path.

URLs and emails are referenced by their own stable identifiers (URL
string, message id, etc.) so they don't need bookmarks.

## URL scheme

All Linkage URLs use the `linkage://` scheme. The scheme is registered in
`Linkage/Info.plist` so macOS routes them back to the app. Any of these
can be triggered with `open "linkage://..."` from a script.

### `linkage://open`

Open a stored entry, a file by path, or any URL.

| Param | Meaning |
|-------|---------|
| `id=<uuid>` | Open the entry with this UUID. Path is re-resolved from bookmark, then handed to the right plugin. |
| `path=<encoded path>` | Open the file at `path` (legacy / hand-built links). Tilde is expanded. |
| `url=<encoded URL>` | Open this URL with the system default handler. |

```sh
open "linkage://open?id=B3B2..."
open "linkage://open?path=/Users/me/Documents/report.pdf"
open "linkage://open?url=https%3A%2F%2Fexample.com"
```

### `linkage://capture`

Capture from the frontmost app via the matching plugin, then act on the
result.

| Param | Meaning |
|-------|---------|
| _no params_ | Show the chooser menu (same as the action hotkey) |
| `action=copyLinkage` (or `1`, `linkage`) | Skip the chooser, copy the linkage link |
| `action=copyMarkdown` (or `2`, `markdown`, `md`) | Copy a markdown link |
| `action=copyFolder` (or `3`, `folder`) | Copy a linkage link for the containing folder (Finder only) |
| `action=copyFile` (or `4`, `file`) | Copy the file URL to the pasteboard (Finder only) |
| `action=loop` (or `5`, `looptocopiedlink`) | Loop the captured target with whatever linkage URL is on the clipboard |

```sh
# Same as hitting the action hotkey
open "linkage://capture"

# Bind to Keyboard Maestro / BetterTouchTool / Raycast to copy a markdown
# link directly without the chooser
open "linkage://capture?action=copyMarkdown"
```

If the frontmost app has no plugin, an HUD toast says so.

### `linkage://store`

Record an external reference and act on it. Useful when the source isn't
a plugin's capture target — e.g., a browser bookmarklet or an Outlook
macro pushing its own data over.

| Param | Meaning |
|-------|---------|
| `url=<encoded URL>` | Store this URL. Outlook (`outlook://`, `ms-outlook://`) and Obsidian (`obsidian://`) URLs are auto-routed to the matching plugin; everything else is stored generically. |
| `path=<encoded path>` | Store a file path (uses `FinderPlugin` to make a bookmark). |
| `title=<encoded>` | Optional human title (page title, email subject, etc.). |
| `action=...` | Same vocabulary as `capture`. Default: `copyLinkage`. |

```sh
# Record a web URL with title and copy a linkage link
open "linkage://store?url=https%3A%2F%2Fexample.com%2Farticle&title=An%20Article"

# Record an Outlook deep link from an external script, copy markdown
open "linkage://store?url=outlook%3A%2F%2F12345&title=Re%3A%20Project%20update&action=copyMarkdown"

# Record a file path
open "linkage://store?path=%2FUsers%2Fme%2FDocuments%2Freport.pdf"
```

### `linkage://history`

Open the history browser.

```sh
open "linkage://history"
```

## Automation recipes

### Bookmarklet to send the current page to Linkage

```javascript
javascript:(function(){
  var u = encodeURIComponent(location.href);
  var t = encodeURIComponent(document.title);
  location.href = 'linkage://store?url='+u+'&title='+t;
})();
```

### Raycast / Alfred / Keyboard Maestro

Bind a macro to run `open "linkage://capture?action=copyLinkage"`. From
any app Linkage understands, it'll copy a linkage link for the current
selection without showing the chooser.

### Obsidian — loop a note to anything

The Obsidian plugin captures the focused window title via System Events
Automation. Workflow:

1. With the note open in Obsidian, fire the action hotkey. The chooser
   pops with the note's title. Pick **1. Copy linkage link**.
2. Switch to the other side (e.g., a Finder file or a browser tab). Fire
   the action hotkey. Pick **5. Loop to copied link**.

Both sides are now looped. On either side, the chooser's **Linked:**
section will surface the other; click to jump straight to it.

The plugin falls back to reading an `obsidian://` URL from the clipboard
if the System Events Automation path isn't granted. If you prefer the
old "Copy Obsidian URL" command flow (built-in to Obsidian, or via the
[Advanced URI](https://github.com/Vinzent03/obsidian-advanced-uri) plugin),
that still works — copy the URL, then trigger Linkage.

### Obsidian markdown links

Standard markdown links work without a plugin:

```markdown
[Quarterly report](linkage://open?id=B3B2-...)
[Re: Project update](linkage://open?id=A1A2-...)
```

Click in reading view (or `⌘+click` in editing view) and Obsidian hands
the URL to macOS, which routes it to Linkage, which dispatches to the
right plugin to open it.

## Project structure

```
Linkage.xcodeproj/                 Xcode project
Linkage/
  LinkageApp.swift                 @main entry, hosts Settings scene
  AppDelegate.swift                Menu bar, action perform, URL handler dispatch
  PreferencesStore.swift           Defaults-backed prefs, hotkeys, launch-at-login
  PreferencesView.swift            SwiftUI preferences window
  HotkeyManager.swift              Carbon RegisterEventHotKey, multi-slot
  HUDWindow.swift                  Floating toast NSPanel
  LinkBrowserView.swift            SwiftUI history panel
  LinkBrowserWindowController.swift  NSPanel chrome + flagsChanged monitor
  LinkHistoryStore.swift           Persistent ordered store of LinkHistoryEntry
  LinkagePlugin.swift              LinkagePlugin protocol, TargetReference,
                                   PluginRegistry, LinkageError
  FinderPlugin.swift               Files via Finder + bookmarks
  URLPlugin.swift                  Generic URLs, browser capture
  OutlookPlugin.swift              Outlook message capture and open
  ObsidianPlugin.swift             Obsidian note capture (System Events / AX / clipboard)
  LinkageURLHandler.swift          Parses linkage:// URLs, dispatches to plugins
  KeyCodeMap.swift                 Key-code → display string / menu equivalent
  Info.plist                       URL scheme registration, LSUIElement, usage strings
  Linkage.entitlements             Apple Events automation entitlement
README.md                          This file
```

## Edge cases

- **No selection in the frontmost app** → toast: "No file selected in
  Finder", "No active tab in Safari", etc.
- **Frontmost app has no plugin** → "Linkage has no plugin for _App_".
- **Action not supported for entry** (e.g., `copyFile` on a URL entry) →
  toast saying so. The chooser and the browser's `⌘`-shortcuts hide
  unsupported actions automatically.
- **File moved on disk** → bookmark is resolved, path updated, existing
  linkage links keep working.
- **File deleted** → row dimmed in history; clicking the link shows a
  "File not found" alert.
- **Linkage not running when a `linkage://` URL fires** → macOS
  auto-launches the app via `CFBundleURLTypes` registration.
- **History was cleared and an old `?id=...` URL is clicked** → alert:
  "This linkage entry is not in your local history."

## Caveats

- The Outlook plugin's classic AppleScript path is fragile under New
  Outlook, which dropped most scripting. The fallback path reads an
  Outlook URL off the clipboard, which is how the "Copy Link" command in
  New Outlook flows in.
- Id-based linkage URLs only resolve on the same machine that recorded
  them, since the bookmark and id live in your local
  `LinkHistoryStore`. Sharing linkage links across machines is not
  supported; that's the trade-off for tracking moves.
- Ad-hoc-signed development builds change cdhash on every rebuild, which
  invalidates Accessibility grants in TCC. The Obsidian plugin tries
  System Events Automation first specifically so you don't fall into
  this trap. If you do, remove and re-add Linkage in
  **System Settings → Privacy & Security → Accessibility**, or run
  `tccutil reset Accessibility com.linkage.Linkage` and re-grant.

## License

MIT. No warranty. Use at your own risk.
