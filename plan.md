# Plan: Zapping TV

**Goal:** remote button opens a fullscreen TV. Zap, volume, simple channel list. Nothing else is reachable.

**Decision:** open-tv spawns a separate mpv window per channel (`src-tauri/src/mpv.rs`), so it never gets the
remote's keys while TV plays. mpv alone can do the whole job. The app is an mpv config folder: `tv/`.
The open-tv code stays untouched and unused.

## Steps
1. [x] `tv/channels.m3u`: official public broadcaster streams only. Check: `tv/check-channels.ps1` plays each one.
2. [x] `tv/scripts/tv.lua` + `input.conf` + `mpv.conf`: zap, last channel, list, resume last watched channel,
       reconnect by itself when a stream dies. Check: `tv/test/run.ps1` (headless, fake channels).
3. [x] Look: overlay with number, logo and name, channel list, greeting. Check: screenshots.
4. [x] `tv/setup.ps1`: logos, autostart and `Ctrl+Alt+T` shortcut on the media PC. Check: shortcuts in a temp folder.
5. [x] `tv/README.md`: setup on the media PC, Flirc mapping, how to change channels, name and buttons.

## Keys (all in `tv/input.conf`)
| Remote | Key | Action |
|---|---|---|
| right / left | `RIGHT`/`PGUP`, `LEFT`/`PGDWN` | next / previous channel; in the list: down / up |
| + / - | Windows volume keys | handled by Windows |
| center | `ENTER` | open list / select |
| Menu | `BS` | close list, never exits |
| Play/Pause | `F9` | last channel |
| keyboard only | `ESC` | exit |

## Open
- Final channel order, including her regional channel.
- Her name: goes in `tv/script-opts/tv.conf`, not committed (public repo).
- Media PC assumed to run Windows.
- Not testable yet: Flirc, Apple Remote, volume keys from the sofa.
