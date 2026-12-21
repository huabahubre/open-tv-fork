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

## Keys (all in `tv/input.conf`)
| Remote | Key | Action |
|---|---|---|
| right / left | `RIGHT`/`PGUP`, `LEFT`/`PGDWN` | next / previous channel; in the overview: later / earlier |
| up / down (+ / -) | `UP`, `DOWN` | volume; in the overview: up / down |
| center | `ENTER` | open overview / watch the selected channel |
| Menu | `BS` | open / close overview, never exits |
| Play/Pause | `F9` | last channel; on photos and podcasts: pause |
| keyboard only | `ESC` | exit |

## Open
- Final channel order, including her regional channel.
- Her name: goes in `tv/script-opts/tv.conf`, not committed (public repo).
- Media PC assumed to run Windows.
- Flirc and the Apple Remote: not working yet, see "Where we stopped".
- Not tested: `Install.cmd` on a PC without mpv (the winget step) and the download from `main` (works once merged).
- Podcasts play the newest episode and continue to older ones. Choosing an episode by hand: later, if she misses it.
- Radio and podcast screen stands still. Burn-in protection: later, if the TV needs it.
- Later: what Play/Pause (`F9`) should do, maybe "repair the sound". Needs to know how the sound breaks on that PC.

## Where we stopped (2026-12-21)
Everything is on the branch `feature/zapping-tv`, draft PR 1 into `main`. The program works with the keyboard.

### Continue on another PC
1. `git clone https://github.com/huabahubre/open-tv-fork`, then `git switch feature/zapping-tv`.
2. Install mpv (`winget install --id shinchiro.mpv --version 0.42.0 --exact`), then run `tv/setup.ps1 -Name "<name>"`.
   It makes the desktop shortcut, `Ctrl+Alt+T` and `tv/script-opts/tv.conf` with the name for the greeting.
   It also adds the program to Windows autostart. On a work PC, delete that shortcut from the Startup folder
   (`shell:startup`), or skip setup and start it with `mpv.exe "--config-dir=<repo>\tv"`.
3. Checks: `tv/test/run.ps1` and `tv/test/install.ps1`, both must end with 0 failed.

Not in the repo, copy by hand if needed:
- `tv/fernbedienung.png`, the photo of the remote. Only needed to rebuild the instruction pages.
- `tv/script-opts/`, `tv/settings.json`, `tv/last-channel.txt`, `tv/podcasts.json`: personal, made again on first start.

### Flirc and the Apple Remote (open)
- The stick (Flirc 2.0, firmware 4.10.7) is seen by Windows as a keyboard. The remote sends a clean signal.
- Problem: the stick saved a different code each time the same button was recorded, so no press is recognised
  afterwards. Its log (`flirc_util.exe device_log -i -p`, Flirc window closed) showed constant short infrared
  flicker with no button pressed. Something near the stick disturbs it: a screen, a lamp or sunlight.
- The stick still holds 20 useless buttons, one of them saved as Escape. Escape exits the program, so it must go.
- Next:
  1. Put the stick away from screens and lamps (USB extension cable) and check with the log that it is quiet.
  2. Flirc: File, Clear Configuration. Then Controllers, Full Keyboard, and record: the four arrows, center = Enter,
     MENU = Backspace, Play/Pause = F9.
  3. Each button must light up its key in Flirc, then test all seven in the program.
- The buttons are stored on the stick, so it can be trained on any PC and moved to the media PC.

### Still to do
- Review of the branch, then mark PR 1 ready. After the merge into `main`, `tv/Install.cmd` downloads the new version.
- Media PC: run `Install.cmd`, check autostart, `Ctrl+Alt+T`, fullscreen, and that sleep mode and update pop-ups
  stay out of the picture.
- Print sizes of the instruction page: `python tv/druck/build.py` rebuilds all of `tv/druck/`.
- Run `tv/check-channels.ps1` every few months, streams die over time.
