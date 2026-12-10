# EncoreForYTMusic

Native macOS YouTube Music client (personal use), SwiftUI, no WebView.

![Explore](docs/screenshots/explore.png)

| | |
|---|---|
| ![An album](docs/screenshots/album.png) | ![An artist](docs/screenshots/artist.png) |
| Albums: play, shuffle, save to your library | Artists: top songs with play counts, albums, subscribe |
| ![Now playing](docs/screenshots/nowplaying.png) | ![The Midnight theme](docs/screenshots/midnight.png) |
| Now playing, with lyrics and the queue a click away | Themes: Midnight, with the accent and font changed |

![Settings → Appearance](docs/screenshots/appearance.png)

Settings → Appearance: themes, light or dark, accent color, backgrounds, fonts and more.

| Repo | What |
|---|---|
| [YTMusicKit](https://github.com/dhimantsoni/YTMusicKit) | InnerTube API client (search, library, playlists, queue, lyrics) |
| [PlayerKit](https://github.com/dhimantsoni/PlayerKit) | stream resolving (native, yt-dlp as fallback), cache, AVQueuePlayer engine, Now Playing |
| EncoreForYTMusic (this) | the app (phase 4), plus the `ytm-cli` dev tool and the phase 1 spike |

YTMusicKit and PlayerKit are pulled in as Swift packages from GitHub by version tag.

## Making a DMG

```bash
scripts/make-dmg.sh
```

Builds `Encore/build/Encore-<version>-<build>.dmg` (or `Encore-<RELEASE>.dmg` with `RELEASE=0.0.1-alpha`): a Release build with yt-dlp and deno inside
(`Encore.app/Contents/Helpers`), so the Mac it's installed on needs neither. The tools come from
their official GitHub releases, pinned in the script (override with `YTDLP_VERSION=` /
`DENO_VERSION=`), and must match the checksums those releases publish; their licenses go in `Contents/Resources/Licenses`. Everything is signed with
the certificate Xcode signs Encore with. Settings → Storage → Check for updates installs newer
yt-dlp releases to `~/Library/Application Support/Encore/bin`, which Encore then prefers.

### Releasing an update

Encore updates itself with [Sparkle](https://sparkle-project.org) from `appcast.xml` on main.
For each release:

1. Raise `CURRENT_PROJECT_VERSION` (Sparkle compares build numbers) and, if it changes,
   `MARKETING_VERSION`, in a pull request.
2. Write the release notes in `notes/<release>.md` (Markdown; Sparkle shows them).
3. `RELEASE=0.0.2-alpha scripts/make-dmg.sh` builds the DMG, signs it with the EdDSA key in
   this Mac's Keychain (account `encore`) and adds it to `appcast.xml`.
4. Publish the GitHub release `0.0.2-alpha` with the DMG attached, then merge the
   `appcast.xml` change: the feed must never point at a DMG that isn't there yet.

Keep a backup of the private key (`generate_keys --account encore -x <file>`, in
`Encore/build/SourcePackages/artifacts/sparkle/Sparkle/bin`) somewhere safe: without it,
installed copies can't be updated.

Not notarized (that needs a Developer ID from the paid Apple Developer Program), so on another
Mac it opens after System Settings → Privacy & Security → Open Anyway. deno is Apple Silicon only.

## Phase 1: playback spike

Proves: yt-dlp resolves an audio URL -> AVPlayer plays it natively (no WebView).

```bash
brew install yt-dlp          # once
cd ~/Developer/EncoreForYTMusic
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

## Credits

- **[Better Lyrics](https://betterlyrics.org)** provides Encore's
  word-by-word lyrics through its free [lyrics API](https://docs.betterlyrics.org). It's off by
  default: turn it on in Settings → Playback → Word-by-word lyrics. When it's on, Encore sends
  each song's title, artist, album and length to Better Lyrics, and falls back to YouTube Music's
  lyrics for songs it doesn't have. An API key is optional (Better Lyrics isn't issuing new ones
  right now); one entered in Settings is kept in the Keychain. Lyrics belong to their
  songwriters and publishers.
- [Sparkle](https://sparkle-project.org) installs Encore's updates.
- [yt-dlp](https://github.com/yt-dlp/yt-dlp) finds each song's audio when Encore can't
  itself (signed out, or without Premium), and [deno](https://deno.com) runs the JavaScript
  yt-dlp needs. Their licenses ship in `Encore.app/Contents/Resources/Licenses`. Encore's own
  stream lookup runs yt-dlp's challenge solver scripts ([ejs](https://github.com/yt-dlp/ejs),
  Unlicense, with meriyah and astring inside) in JavaScriptCore.

## License

MIT. See [LICENSE](LICENSE). Bundled tools keep their own licenses (see Credits).
