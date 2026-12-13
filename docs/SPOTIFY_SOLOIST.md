# Spotify Soloist

Phoniebox can play Spotify natively through Spotify's official Soloist Connect
player. Local files, podcasts, and radio streams continue to use MPD. Spotify
cards are routed to Soloist by default; set `settings/Spotify_Backend` to
`mopidy` to retain the legacy Mopidy Spotify path. The `SPOTIFY_BACKEND`
environment variable overrides that setting for a process.

## Install and configure

1. Install the official binary and systemd units:

   ```bash
   sudo scripts/installscripts/install_spotify_soloist.sh
   ```

   The installer downloads the matching ARM binary directly from Spotify's
   CDN. Spotify does not permit redistributing the binary.
2. Create an app in the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard)
   and obtain the Soloist API key from the [Soloist documentation](https://developer.spotify.com/documentation/soloist).
   Put the key in `/etc/default/spotify-soloist`:

   ```bash
   SPOTIFY_API_KEY=your_api_key
   ```

   Keep this file root-readable only; the installer creates it with mode 600.
   Then start the service:

   ```bash
   sudo systemctl start spotify-soloist.service
   ```

3. On a smartphone signed into the Spotify account, open Spotify's Connect
   device picker and select the Phoniebox. Play something once to complete
   the initial Connect pairing. Soloist then advertises the local Phoniebox
   player for RFID-triggered playback.

## RFID cards

Register a Spotify link in the Web UI as a Spotify stream, or place a Spotify
URI such as `spotify:playlist:<id>` in the folder's `spotify.txt`. A card can
also point directly to a Spotify URI or an `https://open.spotify.com/...` URL.
Supported types include tracks, albums, playlists, episodes, and shows. Web
URLs are normalized to Spotify URIs before playback.

Phoniebox stops MPD before starting Soloist. When local MPD playback starts,
Soloist is paused first. GPIO buttons and Web UI transport commands are routed
to Soloist while a Spotify item is active.

## Binary renewal

Spotify's Soloist binary expires 90 days after it is built. The installer
enables `spotify-soloist-update.timer`, which re-downloads the latest official
binary on boot and then every 60 days. The installer is safe to run manually
as often as needed:

```bash
sudo scripts/installscripts/install_spotify_soloist.sh
```

Check service and renewal status with:

```bash
sudo systemctl status spotify-soloist.service
sudo systemctl list-timers spotify-soloist-update.timer
```
