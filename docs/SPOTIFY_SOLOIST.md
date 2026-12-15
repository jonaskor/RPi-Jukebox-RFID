# Spotify Soloist

Phoniebox can play Spotify natively through Spotify's official Soloist Connect
player. Local files, podcasts, and radio streams continue to use MPD. Mopidy
and librespot are not installed or used for Spotify playback.

## Install and configure

1. Create an app in the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard)
   and obtain the Soloist API key from the [Soloist documentation](https://developer.spotify.com/documentation/soloist).
   Create the root-only key file:

   ```bash
   sudo install -o root -g root -m 600 /dev/null /etc/default/spotify-soloist
   sudo nano /etc/default/spotify-soloist
   ```

   Put the key in the file as a plain value (without quotes):

   ```bash
   SPOTIFY_API_KEY=your_api_key
   ```

2. Install the binary, PipeWire, and the systemd units:

   ```bash
   sudo scripts/installscripts/install_spotify_soloist.sh
   ```

   The installer downloads the matching ARM binary directly from Spotify's
   CDN, stores the API key in Soloist's private state directory, and configures
   PipeWire and WirePlumber for the `pi` user. Spotify does not permit
   redistributing the binary.
   The binary must be compatible with the installed userspace, not just the
   kernel architecture; on a 32-bit Bookworm installation Spotify's current
   ARM32 build may require a newer glibc. The installer checks the binary
   before replacing an existing one and exits if it cannot run.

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
to Soloist while a Spotify item is active, including playback started directly
from Spotify Connect. If Soloist is unavailable, or local MPD is actively
playing while Soloist is paused, controls continue to use MPD.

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
sudo systemctl is-active spotify-soloist.service
sudo systemctl list-timers spotify-soloist-update.timer
```

The `systemctl status` output may include process arguments; do not share it
without checking for secrets. To inspect Soloist logs, use
`sudo journalctl -u spotify-soloist.service -b --no-pager`.
