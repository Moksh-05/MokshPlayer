# Moksh Player

Offline-first Android music player with a Spotify-style interface.

- Plays songs stored on the phone (Music, Download, Documents and any folder you add), fully offline.
- Home, Search and Your Library tabs, full Now Playing screen, queue, Liked Songs, playlists, shuffle, repeat, sleep timer, lock screen and notification controls.
- When online: "Made for you" suggestions based on the artists you play. Full songs come from Audius (free, no ads); otherwise Deezer 30 second previews.
- Import songs, add folders, import a Spotify song list or Exportify CSV (matched against songs on the phone), back up and restore likes and playlists.
- Update button in Settings installs the newest release from this repo.

## Get the app
Open the latest release on your phone and download `MokshPlayer.apk`:
https://github.com/Moksh-05/MokshPlayer/releases/latest

## Build
Every push to `main` runs `.github/workflows/build-apk.yml`: analyze, tests, signed APK, GitHub release.
