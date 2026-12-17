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
9. [x] Fast zapping: pick the best quality of every channel in advance, so mpv opens one stream instead of all
       quality levels (measured: 2.5 s -> 0.55 s on average). While loading the old picture fades to dark, the new one
       fades in. Check: zap time over all channels, `tv/test/run.ps1`.
10. [x] Progress bar with start, end and minutes left, in the banner and the overview. Check: screenshots.
11. [x] Overview as a timeline like on Sky: live picture in the corner, programme details on top, 2 hours per page.
        Right/left: later/earlier programme. Check: `tv/test/run.ps1`, screenshots.
12. [x] Settings screen (last line of the overview): size, text size, distance to the edge, banner time, reset.
        Check: `tv/test/run.ps1`, screenshots with the smallest and largest sizes.
13. [x] Louder at 100: the third press raises the Windows volume, shown as "over maximum".
        Quieter takes that back first. Check: `tv/test/run.ps1` with a fake Windows volume.

## Keys (all in `tv/input.conf`)
| Remote | Key | Action |
|---|---|---|
| right / left | `RIGHT`/`PGUP`, `LEFT`/`PGDWN` | next / previous channel; in the overview: later / earlier |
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
- Later: what Play/Pause (`F9`) should do, maybe "repair the sound". Needs to know how the sound breaks on that PC.
