# lock-in

Turn it on and anything distracting gets blurred over with "Go back to locking in." It blocks Messages, WhatsApp and Discord, and any browser tab titled with YouTube, LinkedIn, WhatsApp or Discord. Clicks are blocked, but the keyboard still reaches the app, so ⌘W closes the tab and ⌘Tab switches away.

It has no window or menu bar icon. You toggle it from a **Lock In** tile in [Vorssaint](https://github.com/vorssaint/vorssaint-utils)'s Dynamic Island, or from a shell.

## Install

```bash
./lock-in/scripts/install.sh
```

The first run asks for Accessibility, which lock-in needs to read window titles. Without it, only whole apps like Messages are blocked.

To add the tile to Vorssaint's island:

```bash
./lock-in/scripts/install-vorssaint.sh
```

This builds Vorssaint v3.4.6 with [the patch](vorssaint/lock-in-tile.patch) and installs it as "Vorssaint (Developer)" next to your regular Vorssaint, so quit the regular one. With `--main` it replaces `/Applications/Vorssaint.app` instead. Then Vorssaint's own updater would remove the tile, and macOS asks again for that app's permissions, so rerun the script after each Vorssaint update. The patch adds Lock In as an island tile and as a button for the island's side and bottom rows. Show it where you want it in Vorssaint's Settings → Dynamic Island. The button shows a filled lock while the mode is on.

## Use

```bash
~/Applications/lock-in.app/Contents/MacOS/lock-in toggle   # or: on, off
```

The mode stays on through restarts until you turn it off.

## What gets blocked

Edit the lists in [Blocklist.swift](Sources/LockInCore/Blocklist.swift), then rerun `install.sh`. Apps are matched by bundle ID. Tabs are matched by a word in the window title, which is case-sensitive.

## How the tile talks to it

The tile and lock-in exchange distributed notifications, so any app or script can drive it:

| Notification | Object | Sent by |
|---|---|---|
| `com.rishabh.lockin.command` | `on`, `off`, `toggle`, `query` | anyone |
| `com.rishabh.lockin.state` | `on`, `off` | lock-in, on each change and on `query` |

## Uninstall

```bash
./lock-in/scripts/uninstall.sh
```
