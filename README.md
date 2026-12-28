<!-- <p align="center">
  <img src="screenshots/banner.png" alt="M-Fy app preview" width="100%">
</p> -->

<h1 align="center">M-Fy</h1>

<p align="center">
  A Spotify-inspired music app built with Flutter, with guided sign-up, playlists,<br>
  liked songs and recommendations in the languages you pick.
</p>

<p align="center">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-0175C2?logo=dart&logoColor=white">
  <img alt="Firebase" src="https://img.shields.io/badge/Firebase-Firestore-FFCA28?logo=firebase&logoColor=black">
  <img alt="Hive" src="https://img.shields.io/badge/Hive-local%20storage-FF7A00">
  <img alt="Platform" src="https://img.shields.io/badge/platform-Android-3DDC84?logo=android&logoColor=white">
</p>

---

## Contents

- [What it does](#what-it-does)
- [Screenshots](#screenshots)
- [How it fits together](#how-it-fits-together)
- [Getting started](#getting-started)
- [Disclaimer](#disclaimer)

## What it does

| Area | Features |
|---|---|
| **Sign-up** | Email, date of birth, gender and profile name |
| **Music taste** | Pick languages, then artists, with search and filters |
| **Home** | Quick picks, Liked Songs and daily recommendations |
| **Playlists** | Create a playlist and add songs, with recommendations |
| **Liked songs** | Search, sort, shuffle and filter chips |
| **Player** | Mini player that stays on screen while you browse |
| **Settings** | Account, privacy, playback and notification sections |

## Screenshots

### 1. Create account

<table align="center">
<tr>
<td align="center"><img src="screenshots/01-signup.png" width="200" alt="Signup"><br><sub><b>Signup</b></sub></td>
<td align="center"><img src="screenshots/03-signup-options.png" width="200" alt="Signup Options"><br><sub><b>Signup Options</b></sub></td>
<td align="center"><img src="screenshots/05-birth-date.png" width="200" alt="Birth Date"><br><sub><b>Birth Date</b></sub></td>
<td align="center"><img src="screenshots/06-gender.png" width="200" alt="Gender"><br><sub><b>Gender</b></sub></td>
</tr>
</table>
<table align="center">
<tr>
<td align="center"><img src="screenshots/07-name.png" width="200" alt="Name"><br><sub><b>Name</b></sub></td>
</tr>
</table>

### 2. Choose your music

<table align="center">
<tr>
<td align="center"><img src="screenshots/08-languages.png" width="200" alt="Languages"><br><sub><b>Languages</b></sub></td>
<td align="center"><img src="screenshots/09-languages-selected.png" width="200" alt="Languages Selected"><br><sub><b>Languages Selected</b></sub></td>
<td align="center"><img src="screenshots/10-artists.png" width="200" alt="Artists"><br><sub><b>Artists</b></sub></td>
<td align="center"><img src="screenshots/11-great-picks.png" width="200" alt="Great Picks"><br><sub><b>Great Picks</b></sub></td>
</tr>
</table>

### 3. Home

<table align="center">
<tr>
<td align="center"><img src="screenshots/12-home.png" width="200" alt="Home"><br><sub><b>Home</b></sub></td>
</tr>
</table>

### 4. Playlists

<table align="center">
<tr>
<td align="center"><img src="screenshots/13-new-playlist.png" width="200" alt="New Playlist"><br><sub><b>New Playlist</b></sub></td>
<td align="center"><img src="screenshots/14-empty-playlist.png" width="200" alt="Empty Playlist"><br><sub><b>Empty Playlist</b></sub></td>
<td align="center"><img src="screenshots/15-add-songs.png" width="200" alt="Add Songs"><br><sub><b>Add Songs</b></sub></td>
<td align="center"><img src="screenshots/16-playlist.png" width="200" alt="Playlist"><br><sub><b>Playlist</b></sub></td>
</tr>
</table>

### 5. Liked songs

<table align="center">
<tr>
<td align="center"><img src="screenshots/17-liked-songs.png" width="200" alt="Liked Songs"><br><sub><b>Liked Songs</b></sub></td>
</tr>
</table>

### 6. Settings

<table align="center">
<tr>
<td align="center"><img src="screenshots/18-settings.png" width="200" alt="Settings"><br><sub><b>Settings</b></sub></td>
</tr>
</table>

## How it fits together

```mermaid
flowchart LR
    UI[Flutter screens] --> TP[TrackProvider]
    TP --> H[(Hive on device)]
    TP --> FS[(Cloud Firestore)]
```

## Getting started

```bash
# from the project root
flutter pub get
flutter run
```

> Add your own Firebase configuration (for example with `flutterfire configure`) before running.

## Disclaimer

M-Fy is a learning project and is not affiliated with Spotify. Music, artwork and artist images belong to their owners.
