# Fernsehen

A fullscreen TV for someone who does not want to use a computer: one button starts it, two buttons
change the channel, two change the volume, and an overview shows what is on now and next. Besides TV it has radio, podcasts and a slideshow of her photos. It is [mpv](https://mpv.io) with a small script, nothing to build.

## Install (Windows)
Open [Install.cmd](https://github.com/huabahubre/open-tv-fork/blob/main/tv/Install.cmd), click "Download raw file"
(the arrow at the top right), and double-click the downloaded file.
Windows may warn about a file from the internet: "More info", then "Run anyway".

It installs mpv 0.42.0 if it is missing, puts this `tv` folder into `%LOCALAPPDATA%\Zap`, asks for the name
for the greeting and runs `setup.ps1`: logos, the photo folder, start with Windows, and `Ctrl+Alt+T` on a desktop
shortcut. Pressing that while the TV runs restarts the TV, so it also fixes a stuck one.
Run it again to update. The channel list, name and settings on that PC stay.
To undo: restart Windows after deleting `Fernsehen` from the desktop, `Fernsehen` and `Fernsehen Taste` from
`shell:startup`, and the folder.

[Anleitung.pdf](Anleitung.pdf) is one page to print and put next to the remote. [Hilfe.pdf](Hilfe.pdf) has every button and key, and answers to common questions.

## Buttons
Flirc turns the Apple Remote into a keyboard, so these keys on a normal keyboard do exactly the same.

| Remote button | Key | While watching | In the overview | In the settings |
|---|---|---|---|---|
| right | Right arrow | next channel | later programme | more |
| left | Left arrow | previous channel | earlier programme | less |
| up (+) | Up arrow | louder | up | up |
| down (-) | Down arrow | quieter | down | down |
| center | Enter | open the overview | watch this channel | done |
| Menu | Backspace | open the overview | close it | done |
| Menu, kept pressed for 1.5 seconds | Backspace | close the TV | same | same |
| Play/Pause | Ctrl+Alt+Shift+F12 (keyboard: F9) | back to the last channel. Photos and podcasts: pause | same | same |
| Play/Pause, TV closed | Ctrl+Alt+Shift+F12 | start the TV | | |
| long press (optional) | Ctrl+Alt+T | start or restart the TV | | |

In Flirc choose the "Full Keyboard" controller and click the key for each button.
Play/Pause is the exception, it sends Ctrl+Alt+Shift+F12. With the Flirc window closed, run
`flirc_util.exe record_api 7 69` (7 = Ctrl+Shift+Alt, 69 = F12) and press Play/Pause. Not F24: Flirc only reports keys up to 101.
That combination is caught by `taste.ps1`, which `setup.ps1` starts hidden with Windows: it starts the TV, or passes Play/Pause
to the running one. First it closes an open Windows search or start menu, which would cover the TV. It is a script, not a program file, because Smart App Control blocks unsigned programs. Nobody types it by accident, so it never disturbs anyone using the PC.
If the PC sleeps, allow Flirc to wake it: Device Manager, Keyboards, the Flirc entry, Power Management.
The volume is the TV program's own. Pressing louder three times at its maximum raises the Windows volume too, shown
as "Über Maximum". Quieter takes that back first. Keeping the button pressed never goes beyond the maximum.
Never map Esc: it exits the TV and is meant for the real keyboard.
Save the Flirc configuration as `flirc/apple-remote.fcfg`.

## Settings on the TV
The last line of the overview (press up on channel 1) opens them: colours (six sets), size, text size, distance to the edge, how long the
info stays after zapping, and a reset. The bottom of the screen shows the effect right away. Saved in `settings.json`.

## Change the channels
Open `channels.m3u` in Notepad. Every channel is two lines: `#EXTINF` with its name, then its address.
The order in the file is the order on TV.

- **Move:** cut both lines and paste them somewhere else.
- **Remove:** delete both lines.
- **Rename:** change the text after the last comma.
- **Add:** add two lines. `tvg-logo` is the address of a logo, `tvg-id` names the logo file and finds the programme.

Then run `check-channels.ps1`, run `setup.ps1` if there are new logos, and restart the TV.

Only streams from the broadcasters' own servers are in the list. RTL, Sat.1, ProSieben, VOX and the like do not
offer a free stream, so they are missing.

## Photos, radio, podcasts
`group-title` in `channels.m3u` says what a channel is. Without it, it is TV.

| `group-title` | Address | What it does |
|---|---|---|
| `Fotos` | `fotos:` | Shows all pictures in `Pictures\Fernsehen` and its subfolders, mixed, 10 seconds each, forever. Put pictures or whole folders there. |
| `Radio` | the stream | Plays it and shows the station and the current title. |
| `Podcast` | the RSS feed | Plays the newest episode, then older ones. It continues where she stopped, until a newer episode is out. |

## Change other things
| What | Where |
|---|---|
| What a button does | `input.conf` |
| Zap with up / down instead | `input.conf`: swap `next`/`prev` with `louder`/`quieter` |
| Her name | `setup.ps1 -Name "..."` |
| The name of the program | `title=` in `mpv.conf`, then `setup.ps1` |
| The photo folder, seconds per photo | `photos=` in `script-opts/tv.conf`, `image-display-duration` in `mpv.conf` |
| A command that repairs the sound, run at the start and 1 second after the last volume press | `audiofix=` in `script-opts/tv.conf`, without quotes |
| Size, text size | on the TV, see above |
| More colour sets, timings | top of `scripts/tv.lua` |

## Programme
Title, times and description come from the public programme pages of ARD and ZDF, fetched every 30 minutes.
No account or key. They are not documented for other programs, so they can change without notice. The TV then
still works, only without programme text. The PC must run on German time.

If a channel has no signal, the TV says so and keeps trying. If that lasts for days, the broadcaster
probably moved the stream: look up the new address in
[iptv-org](https://github.com/iptv-org/iptv/blob/master/streams/de.m3u) and use only the broadcaster's own servers.

## Fast zapping
The TV picks the best quality of every channel in advance and opens only that one, which takes about 0.6 seconds
instead of 2.5. These small files are in `%TEMP%`. If one is outdated, the TV uses the normal address by itself.

## Test
`test/run.ps1` presses every button in a window outside the screen, without sound or network. `test/install.ps1`
runs the installer into a temporary folder. `check-channels.ps1` tries every real channel.
