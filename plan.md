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
6. [x] TV guide: what is on now and next, from the public programme APIs of ARD (19 channels) and ZDF (ZDF, KiKA).
       Check: `tv/test/run.ps1` with a made-up programme.
7. [x] Banner shows title, time and description. Channel list becomes an overview: now, next, description of the
       selected programme. Check: screenshots with real data.
8. [x] Everything works with the 7 buttons of the Apple Remote. Up/down: volume, in the overview: move.
       Check: `tv/test/run.ps1`.

## Keys (all in `tv/input.conf`)
| Remote | Key | Action |
|---|---|---|
| right / left | `RIGHT`/`PGUP`, `LEFT`/`PGDWN` | next / previous channel; in the overview: down / up |
| up / down (+ / -) | `UP`, `DOWN` | volume; in the overview: up / down |
| center | `ENTER` | open overview / watch the selected channel |
| Menu | `BS` | open / close overview, never exits |
| Play/Pause | `F9` | last channel |
| keyboard only | `ESC` | exit |

## Open
- Final channel order, including her regional channel.
- Her name: goes in `tv/script-opts/tv.conf`, not committed (public repo).
- Media PC assumed to run Windows.
- Not testable yet: Flirc and the Apple Remote itself.
