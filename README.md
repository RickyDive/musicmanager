# Music Manager

🇬🇧 English · [🇮🇹 Italiano](README_ITA.md)

A macOS app that transfers music, albums and playlists from the **Music** app library to a **Garmin** watch (Fenix, Forerunner, Edge…) over USB (MTP), and manages what is on the watch.

> **Version 2.6.** Feedback is welcome: open an [Issue](https://github.com/RickyDive/musicmanager/issues/new/choose).
> Independent project, not affiliated with or endorsed by Garmin or Apple.

> **Scope:** music flows one way, from your Mac library to the device. The app never copies audio from a device and does not access other devices' libraries. See [docs/SCOPE.md](docs/SCOPE.md).

## Requirements
- **Apple Silicon** Mac, **macOS 26** or later
- Garmin watch with music support, USB cable
- DRM-free tracks in mp3 / m4a / aac

## Installation
Download the DMG from the [Releases](https://github.com/RickyDive/musicmanager/releases) page and follow **[docs/INSTALL.md](docs/INSTALL.md)**.
The app is not notarized (I don't have an Apple Developer account): on first launch macOS blocks it. The most reliable way to open it is one Terminal command, `xattr -cr "/Applications/Music Manager.app"` (the *System Settings ▸ Privacy & Security ▸ Open Anyway* route can hang on macOS 27). libmtp and libusb are bundled: **Homebrew is not required**.

## Main features
- Browse the Music library (Playlists / Artists / Albums / Songs) and see which tracks can be transferred.
- Reads the watch's `Music` folder with the same organization (Songs, Albums, Artists, Playlists).
- Sends tracks, albums, artists or whole playlists using an `Artist/Album/track` layout, verifies every file arrived and skips what is already there.
- `.m3u8` playlists are recreated from scratch and verified on the device after sending.
- **Custom Playlist**: build a playlist from any tab, save it to a file or to Music, send it to the watch.
- **Custom Wizard**: a magic-wand button in the Custom Playlist builds a playlist for you from a duration (even from a PacePro), BPM or your running cadence, genres, keywords and limits per artist and album, from any library.
- **PowerSongs**: mark the tracks you want whatever the rhythm (also from your Apple Music favorites); the Wizard spreads them along the playlist.
- **Run Map**: open an activity exported from Garmin Connect (FIT, TCX or GPX file) or straight from the connected watch, and see the run's track on a map, with a slider that estimates which track of a playlist you were listening to at each point (see below).
- Storage bar (System, Data, Maps, Services, Music, incoming selection) with tooltips; streaming-service storage is detected, never touched.
- Artwork, mini player with AirPlay, remote libraries (SMB), deletion and cleanup of the Music folder.
- **External Drive Libraries**: browse and send music kept in a folder on a USB drive, disk or network folder, with the app's own index (only formats your Garmin accepts; nothing is written to your files).
- **Right-click menus** for every context: songs (full menu: Send to Custom / Device, Artwork Online Fix, Go to Album / Artist, Find Similar, Show in Playlist), playlist / album / artist headers (two Send rows naming the item and its song count) and the whole mini player. Subtitles show how many songs can actually be sent, e.g. "2 albums / 37 songs (6 transferable)".
- Mini player: mute button that remembers the previous volume.
- All dialogs (Fix Artwork, transfer report, Find Similar, delete, send summary…) are centred glass panels.
- Notification bell: the dot shows the most severe unread message (red = error, orange = warning).
- Network libraries (SMB): mounted at launch (3 attempts, only if the server answers), with the real server host saved so it works even when the share name does not resolve; unreachable servers show an orange (offline) or red (no server) notice instead of a system dialog.
- Interface in English and Italian.

## Reporting a problem
Menu **Help ▸ Copy Diagnostic Information**, then open an [Issue](https://github.com/RickyDive/musicmanager/issues/new/choose) and paste the text. Also: *Help ▸ Show Log in Finder*. Scenarios to try: [docs/TESTING.md](docs/TESTING.md).

## If the watch is not detected
1. Quit Garmin Express, Garmin Connect, OpenMTP, Android File Transfer, Image Capture.
2. Unlock the watch and set USB mode to MTP / "Storage".
3. Unplug and reconnect the cable.

## Podcasts and Full Disk Access
To read Apple Podcasts, macOS requires the Full Disk Access permission (System Settings › Privacy & Security). Because the app is not notarized, macOS ties the permission to the exact build: after an update, or a new build, Music Manager can stay in the list with the switch on and still be refused. In that case switching it off and on is not enough: close the app, select it in the list, press “−”, add it again with “+” (switch on), then reopen the app and open the Podcasts tab. On macOS 27.3 the system may offer to choose only some folders: to read the podcasts choose “Ignore System Protections” (in the Italian system: «Ignora le protezioni di sistema») and confirm.

## Building from source
```bash
brew install libmtp libusb xcodegen
xcodegen generate
open MusicManager.xcodeproj
```
To build the DMG: `Scripts/build-release.sh` (see [docs/RELEASING.md](docs/RELEASING.md)).

## Run Map
**File ▸ Open Activity…** opens a separate window that shows the track of a run (or another activity) and matches it with a playlist: for every moment it estimates which track was playing.

**Getting the file.** In Garmin Connect (web), open the activity, use the gear ▸ **Export Original**: it downloads a ZIP that contains the `.fit` file. Extract it and open it with File ▸ Open Activity… or drag it onto the window. The file stays where it is: it is not copied or saved.

**From the watch.** **File ▸ Open Activity from Device…** lists the complete activity files in `Garmin/Activity` of the connected watch (sport icon, name, distance, time, newest first); the one you choose is copied to a temporary folder, opened and deleted as soon as it has been read. Nothing is written to the watch. If the cable is unplugged during the reading, the list says so and reads again by itself when the watch comes back (or with **Read again**).

**Formats.** Besides FIT, TCX and GPX files are accepted. A GPX is treated as a recorded activity when time is on at least 90 % of its points and heart rate or cadence on at least 10 %; otherwise it is a race route (see the forecast below).

**What it shows.**
- The title is the activity type read from the file (Running, Trail, Treadmill…), with the start place when Apple Maps is on. The window title carries the file name.
- A time slider with play and speed (×1, ×10, ×30, ×60, ×120), and for each point distance, pace, heart rate, cadence and the track playing with the stats of its stretch. Pace is always in km.
- The playlist is chosen from a menu: the open Custom, a Music playlist or a device playlist. The **estimate** uses the playlist order and track durations, assuming they were played from the start, in order and without skips, starting at the beginning of the activity: a FIT activity has already been done, so there is no offset. Only the GPX forecast has an **offset** (in minutes, from the PacePro delay). Time is wall-clock: if the timer pauses, the music keeps playing. The watch does not record which tracks were played, so this is an estimate, not data.
- **Music at ×1**: at ×1 speed, with a playlist chosen, the music really plays from the point you are at; moving the slider re-syncs it at once. Tracks from the Custom and Music with a readable file on the Mac play; streaming-only, protected and device-playlist tracks are skipped.

**Race forecast (GPX).** Run Map also opens a `.gpx` route, such as the ones race organizers publish (File ▸ Open Activity…, or drag it in): either a FIT activity or a GPX route, never both. The route gets its times from a **PacePro profile** saved in the Runners panel of the Custom Playlist (chosen in a menu in the window; set and save the PacePro first). The profile's initial delay becomes the music offset, so you can simulate the playlist along the route: track by track, with elevation and grade instead of heart rate and cadence, total climb and descent in the header, and the route's points of interest drawn with their names. Beyond the PacePro distance the last pace is kept. Times, heart rate and cadence inside the GPX are ignored.

**From the Custom Playlist.** While the Custom plays with PacePro on, double-click the bar with the runner figure in the player: the music pauses and Run Map opens from that exact point, in play at ×1, with the PacePro and the playlist of the Custom (the first time it asks for the GPX or FIT file, then it reuses the last one). With a FIT activity, the real run is shown and a note tells how far ahead or behind the PacePro it was at the distance reached. When you close the window the Custom resumes from where Run Map got to; edits made in the Custom meanwhile are taken into account the next time.

**Kilometre markers.** A teal capsule «Km 1», «Km 2»… (the same look as in the Custom list) marks where the track completes each kilometre, on Apple Maps and on the simplified background; zooming out shows fewer of them. With a FIT activity opened from the Custom with PacePro on, each capsule also shows how far ahead or behind the PacePro you were at that point (e.g. «Km 3 · ahead 0:12»); nothing is shown when they match. Units follow the PacePro (km or mi), or Settings ▸ General ▸ Running unit.

**Map.** By default the track is drawn on a simplified background, with no network. With **Apple Maps** on you get Apple's map and the **View** menu (Standard, Satellite, Hybrid). **Follow the track** tilts the map in 3D and turns it with the direction of travel: during playback the map ignores trackpad gestures, and you use the + / − buttons and the tilt slider (zoom from 60 to 1500 m); when paused the map is free. Without following, if you zoom in during playback, the map keeps the marker at the centre and scrolls under it (no rotation). On the satellite views ×60 and ×120 are not available while following the track (without following all speeds are allowed), and in 3D the track may vanish near the camera or look thicker in the distance. The photorealistic 3D of the satellite views is drawn by MapKit: with a slow or unstable network it may, in rare cases, hit an internal MapKit error and close the app (seen in testing while pausing and once, in a development build, while resizing the window with «Follow the track» on Satellite; not repeated in the release build).

**Privacy.** GPS points stay in memory: they never go to logs, files or other servers. With Apple Maps on, Apple receives the tile requests of the area (much more data with satellite) and, for the title, **only the start and finish points rounded to about 1 km**; never the route. With the map off nothing from the file leaves the Mac; to show the name of the recording watch from its product code, Run Map may download Garmin's public list of devices (the one already used for device pictures; nothing from your file is sent).

## Privacy
The app sends no data to servers of its own. Optional feature (off by default): the check for the watch's software and maps updates asks Garmin's servers whether a new version exists, sending the contents of `GarminDevice.xml` through an undocumented service. The app asks for your consent the first time a watch is connected, and you can change it in Settings.

## What is new in 2.6
- **Custom Wizard**: builds a Custom Playlist from a duration (even from a PacePro), BPM with tolerance or your cadence taken from your runs, genres, keywords in title and artist, limits per artist and album; works on any library; replace a single track of the result.
- **PowerSongs**: tracks you want whatever the rhythm, recognised across libraries, filter in the Songs list, import from your Apple Music favorites (File ▸ Import Favorites as PowerSongs…).
- **Run Map**: your activities (FIT, TCX, GPX) on a map with the music along the track, Garmin-style dial, kilometre markers, 3D «Follow the track», race forecast from a GPX route, open from the Custom Playlist or straight from the watch.
- **What's New panel** at the first launch of a new major version (Help ▸ What's New in This Version).
- **Podcasts**: clearer note on Full Disk Access, including macOS 27.3.
- **Fix**: «Interface uses the selection color» now applies to the whole top bar of Settings and to the Custom tools of the main window.

Release text: [docs/RELEASE-NOTES-2.6.md](docs/RELEASE-NOTES-2.6.md).

## What is new in 2.5.1
- **Fix**: crash when dragging the player's progress bar; clear message when the network drops while a remote library is being copied.
- **Custom Playlist for runners**: live PacePro forecast in the player (running time, distance, split and pace, runner figure, «km N» signs), **Running Tool** panel with saved settings, PacePro in miles (Settings ▸ General ▸ Running unit), pace calculator, easier PacePro entry, «Mid» song following the middle of the race.
- **Garmin device**: update notes recovered after an update made outside the app and completed once a day, maps checked together with the software, new device window with summary and consent, remove a single stored device, panel after «Disconnect», «Product Code».
- **Podcasts**: episode description in the list.

Release text: [docs/RELEASE-NOTES-2.5.1.md](docs/RELEASE-NOTES-2.5.1.md).

## What is new in 2.5
- **MusicManager Server**: read a Music library from another Mac through a compact `library.json`, no XML to export by hand (macOS 12 or later on the server side).
- **Podcasts**: send the episodes you already downloaded in Apple Podcasts to the watch (MP3 only; nothing is downloaded).
- **Fix Artwork**: the online search goes through the artist's whole discography, offers every edition of an album and ignores «The» / «Best Of» differences; the «songs without cover» filter is faster and never leaves an empty list.
- **Custom Playlist**: PacePro (km per song) with up to 12 splits.
- **Interface**: preview mode in the mini player, Albums quick switch (alphabetical / date added), one «External Sources» table, pill-shaped device bar, redesigned welcome window, experimental user profiles.
- **Direct Copy**: a prompt before duplicating files already in the playlist.

Release text: [docs/RELEASE-NOTES-2.5.md](docs/RELEASE-NOTES-2.5.md).

## What is new in 2.3
- **Speed with very large libraries**: measured on a 55,000-song network library, freezes of 1–15 s on clicks became mostly under 1 s, memory stays around 400–700 MB instead of reaching 1.6 GB, and typing to jump in a list went from 7–15 s to 0.01–0.2 s. A *Detailed log* option in Settings records timings for diagnostics.
- **Playlists**: the same folders as in Apple Music (local library), a thumbnail for every playlist, and *Send* offers to add the songs to the playlist selected on the watch.
- **Albums, Artists, Songs**: albums by date added, an Artists tab with round thumbnails (Artist ▸ Albums ▸ Songs), typing in lists that ignores leading articles («rolling» finds «The Rolling Stones»), and a text size that also scales the second line.
- **Custom Playlist**: *Artist first* option, ×N badges for repeated artists, albums or songs, clearer selection.
- **Fix Artwork**: up to 10 online candidates, **Revert** to Music's own cover, add a cover by hand (drag and drop or ⌘V), and an «Ignore the whole album?» question.
- **Watch and playback**: an icon marks the songs that are in a playlist on the watch; software and maps update notices; the **Apple TV remote** controls playback; saving to Music runs in batches with a progress capsule and a Cancel button.
- **Licence**: GNU GPL v3 or later notices in every source file, in the About window and in the disk image (`LICENSE.txt`).

**Good to know:** with remote libraries the first read is slow and later opens are instant; typing in lists positions only on the first letter there, so use the magnifier search. With two shares of the same name the Finder can keep an empty «ghost» entry after unmounting (`killall Finder` or a restart clears it). The software update check follows Garmin's staged distribution, as Garmin Express does.

**Known limits:** not tested on macOS 26 (developed and tested on macOS 27.3 and 27.3.1); not notarized (see [docs/INSTALL.md](docs/INSTALL.md) if the first launch is blocked); lossless formats are not converted or sent; playlists found in a drive folder are not imported; very old AirPlay receivers may be refused by macOS itself; playlist files as `.m3u` for a device that declares only M3U could not be tested.

Full history: [CHANGELOG.md](CHANGELOG.md). Release text: [docs/RELEASE-NOTES-2.3.md](docs/RELEASE-NOTES-2.3.md).

## License and official version
Music Manager is free software: you can redistribute it and/or modify it under the terms of the **GNU General Public License, version 3 or (at your option) any later version** ([LICENSE](LICENSE) file). It comes with no warranty. Copyright (C) 2026 Riccardo Colaiori (cr.developer).
- You may use, study and modify the code; if you distribute a modified version, you must give its recipients the source code under the same license.
- **Official version:** the only official channel is the [Releases](https://github.com/RickyDive/musicmanager/releases) page of this repository. Always compare the DMG's hash with the attached `.sha256` file (`shasum -a 256 <file>.dmg`).
- **Sources:** the source code of every release is in this repository: final releases on the `main` branch (tags `vX.Y`), betas on the `beta` branch (tags `vX.Y-BetaN`). The «Source code» archives on each [Release](https://github.com/RickyDive/musicmanager/releases) page contain exactly the sources of that build.
- Modified and redistributed versions must use a different name and must not present themselves as official or as endorsed by the author.
- Changes are proposed through a Pull Request; the author reviews and accepts them. Contributions are accepted under the same license (GPL v3 or later).
- **Thanks to [mcoliver](https://github.com/mcoliver):** the build and release workflows in `.github/` (build check on pull requests, draft release on tags; GPL v3 or later) are his contribution, and the idea of sending Apple Podcasts episodes to the watch comes from his script [fixPodcastMetadata](https://github.com/mcoliver/fixPodcastMetadata) (MIT licence; no code from it is used).

Bundles **libmtp** and **libusb** (LGPL 2.1+), dynamically linked: see [licenses/](licenses/README.md). Their sources: https://github.com/libmtp/libmtp and https://github.com/libusb/libusb; the versions included are listed in the notes of each release. Technical notes: [docs/PROJECT-NOTES.md](docs/PROJECT-NOTES.md).
