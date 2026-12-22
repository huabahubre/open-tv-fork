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
14. [x] Colours: a modern dark look, and a "Farben" line in the settings with several palettes.
        Check: `tv/test/run.ps1`, pictures of every palette next to the old look.
15. [x] Name and logo: "Zap" (one place: `title=` in `tv/mpv.conf`), a round button with a small remote,
        start screen with logo, greeting and loading dots. Check: picture of the start screen.
16. [x] Photo channel: all pictures of one folder (with subfolders) as an endless random slideshow.
        Check: `tv/test/run.ps1` with test pictures, and with an empty folder.
17. [x] Radio and podcast channels: radio streams, and podcast feeds that play the newest episodes and remember
        where she stopped. Play/Pause pauses there. Check: `tv/test/run.ps1` with a local feed.
18. [x] 100 to 150 channels, only streams the broadcasters publish themselves, in the usual German order.
        Check: `tv/check-channels.ps1` plays every one.
19. [x] `tv/Install.cmd`: one file from GitHub that installs mpv and the TV on any Windows PC.
        Check: install into a temp folder.
20. [x] `tv/Anleitung.pdf`: one printable A4 page in German with a drawing of the remote. Check: look at the PDF.
21. [x] Start button: Play/Pause on the remote sends Ctrl+Alt+Shift+F12 (Flirc cannot send F24). `tv/taste.ps1` runs hidden from Windows
        start: TV closed, it starts it; TV open, it sends Play/Pause through mpv's pipe `zap-tv`. A script, because
        Smart App Control blocks a self-built exe. Check: the key starts the TV, again = last channel, `install.ps1`.

## Keys (all in `tv/input.conf`)
| Remote | Key | Action |
|---|---|---|
| right / left | `RIGHT`/`PGUP`, `LEFT`/`PGDWN` | next / previous channel; in the overview: later / earlier |
| up / down (+ / -) | `UP`, `DOWN` | volume; in the overview: up / down |
| center | `ENTER` | open overview / watch the selected channel |
| Menu | `BS` | open / close overview, never exits |
| Play/Pause | `Ctrl+Alt+Shift+F12` (keyboard: `F9`) | TV closed: start it. Else last channel; on photos and podcasts: pause |
| keyboard only | `ESC` | exit |

## Open
- Final channel order, including her regional channel.
- Her name: goes in `tv/script-opts/tv.conf`, not committed (public repo). `Install.cmd` asks for it.
- Not tested: `Install.cmd` on a PC without mpv (the winget step) and the download from `main`. Both happen on the final PC.
- Podcasts play the newest episode and continue to older ones. Choosing an episode by hand: later, if she misses it.
- Radio and podcast screen stands still. Burn-in protection: later, if the TV needs it.
- Later, if she misses them: the private channels (ProSieben, Sat.1, RTL, VOX, sixx, RTL II, Kabel Eins).
  They publish no free streams, only DRM apps (Joyn, RTL+) that mpv cannot play. The house has cable: many cable
  networks send them unencrypted in SD, and a FRITZ!Box Cable passes them to the PC as a playlist mpv can play.
  WELT (was N24) and n-tv may have free streams of their own: check before adding.

## Where we stopped (2026-12-22)
Done and merged into `main`. Tested on the laptop (Windows 11, Smart App Control on): `tv/test/run.ps1` and
`tv/test/install.ps1` 0 failed, all seven remote buttons, Play/Pause starts the TV, and wakes the laptop from sleep.
The first test run on a fresh PC once had 14 failures (photo, radio, podcast); the runs after it had none.

### Flirc and the Apple Remote (works)
- The stick is trained and holds the buttons itself: arrows, center = Enter, MENU = Backspace,
  Play/Pause = Ctrl+Alt+Shift+F12 (`flirc_util.exe record_api 7 69`). Backup: `tv/flirc/apple-remote.fcfg`.
- Not F24: Flirc only reports keys up to code 101, Windows never saw F24.
- The Flirc software is not needed on the final PC. Only to retrain: install it, File, Load Configuration.

## Final PC: step by step
1. Plug in the Flirc stick (best with a USB extension cable, away from the screen and lamps).
2. Download `tv/Install.cmd` from GitHub (`main`, "Download raw file") and double-click it.
   Windows may warn: "More info", "Run anyway". It installs mpv, puts the TV into `%LOCALAPPDATA%\Zap`,
   asks for her name ("Mama") and sets up: autostart, desktop icon with `Ctrl+Alt+T`, and the start button.
3. Restart Windows. The TV must start by itself, fullscreen, with "Hallo Mama!".
4. Test all seven buttons. Then close the TV with Esc and press Play/Pause: the TV starts.
5. Sleep: Settings, Accounts, Sign-in options, "If you've been away, when should Windows require you to sign in
   again?" = Never. Otherwise the TV starts behind the lock screen.
6. Device Manager, Keyboards, "HID Keyboard Device" of the Flirc (details: VID_20A0), Power Management:
   "Allow this device to wake the computer". Check: `powercfg -devicequery wake_armed` lists it.
   Put the PC to sleep, press Play/Pause once: it wakes and the TV runs.
7. Check that Windows update pop-ups and notifications stay out of the picture (Focus / Do not disturb).
8. Audio fix, see below.
9. Put the printed instructions next to the TV: `tv/druck/` (sizes) or `tv/Anleitung.pdf` (A4).

### Audio fix (to do on the final PC, with Claude there)
There is a command that repairs the audio driver and the receiver. It must run once when the TV starts and
once when she changes the volume. The command itself is only on that PC, so it is added there:
- Put the command into `tv/script-opts/tv.conf` (an option like `audiofix=...`), not into the repo.
- In `tv/scripts/tv.lua`: run it with `mp.command_native_async` (`subprocess`, `playback_only = false`) at startup
  and after a volume change. Volume keys repeat when held: run it once, a second or so after the last press.
- Test it, then update with `Install.cmd` or copy the files into `%LOCALAPPDATA%\Zap`.

### Upkeep
- Run `tv/check-channels.ps1` every few months, streams die over time.
- Print sizes of the instruction page: `python tv/druck/build.py` (needs Pillow and `tv/fernbedienung.png`).
- Updates: change the repo, merge into `main`, run `Install.cmd` again on the final PC. Name and channels stay.