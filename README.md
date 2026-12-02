# YTMusicClient

Native macOS YouTube Music client (personal use), SwiftUI, no WebView.

| Repo | What |
|---|---|
| [YTMusicKit](https://github.com/dhimantsoni/YTMusicKit) | InnerTube API client (search, library, playlists, queue, lyrics) |
| [PlayerKit](https://github.com/dhimantsoni/PlayerKit) | yt-dlp stream resolver, cache, AVQueuePlayer engine, Now Playing |
| YTMusicClient (this) | the app (phase 4), plus the `ytm-cli` dev tool and the phase 1 spike |

YTMusicKit and PlayerKit are pulled in as Swift packages from GitHub by version tag.

## Phase 1: playback spike

Proves: yt-dlp resolves an audio URL -> AVPlayer plays it natively (no WebView).

```bash
brew install yt-dlp          # once
cd ~/Developer/YTMusicClient
swift run ytm-spike dQw4w9WgXcQ --no-play                 # just test URL resolving
swift run ytm-spike dQw4w9WgXcQ                           # resolve + play 20s
swift run ytm-spike <videoId> --browser safari            # with your Premium cookies
swift run ytm-spike <videoId> --cookies-file ~/cookies.txt
```

Notes:
- Reading Safari cookies needs Full Disk Access for your terminal app
  (System Settings > Privacy & Security > Full Disk Access). Chrome works without it
  but may show a Keychain prompt. A Netscape-format `cookies.txt` also works.
- With Premium cookies you should see `itag 141` (~256 kbps AAC). Without them,
  expect `itag 140` (~128 kbps).
- If playback fails with a 403, send me the full output.

## Dev CLI

```bash
swift run ytm-cli login                      # headers from the clipboard (see YTMusicKit README)
swift run ytm-cli search "daft punk" [--filter songs]
swift run ytm-cli playlist <id> | queue <videoId> [--radio] | lyrics <videoId>
swift run ytm-cli whoami | library | liked | songs
swift run ytm-cli play <videoId> | play --playlist <id>   # n p t s r l q while playing
```
