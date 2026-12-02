# Design decisions

The running record of what we've agreed for the app's look and feel. Phase 4 moves in
small steps; each step is agreed here before it's built.

## Agreed

| Area | Decision | Agreed |
|---|---|---|
| Style | Apple Music for Mac as the reference; native SwiftUI, no WebView | 12/3/26 |
| Window | Sidebar on the left, content on the right; pages open with a large header (artwork, title, owner, Play / Shuffle) above the track list | 12/3/26 |
| Sidebar | Search field · Home · Explore · Radio · Library (Recently added, Artists, Albums, Songs, Liked music) · Playlists (your playlists by name) | 12/3/26 |
| Player | Floating capsule mini player over the bottom of the content; content scrolls underneath | 12/3/26 |
| Expanding | Clicking the capsule opens a full now-playing view: big artwork, artwork-tinted background, scrubber; lyrics and queue as side panels | 12/3/26 |
| Appearance | Follows the system; dark mode designed and polished first | 12/3/26 |
| Artwork color | Subtle tint: page headers and the now-playing view pick up a soft color from the artwork; everything else stays neutral | 12/3/26 |
| Accent | Taken from the current song's artwork (active shuffle/repeat/lyrics, links, selection). Must be lifted or darkened until it keeps readable contrast on the dark capsule and in light mode; fall back to the system accent when the artwork has no usable color | 12/3/26 |
| Capsule layout | Matches the Apple Music capsule (reference screenshot, 12/3/26). Left: shuffle and repeat small and dimmed when off, accent when on; previous, play/pause (largest), next solid. Middle: square artwork with slightly rounded corners, bold title, artists below that fade out at the edge (no "…"). Right: more (…), lyrics (accent while open), queue, AirPlay, volume. SF Symbols: `shuffle`, `backward.fill`, `pause.fill`/`play.fill`, `forward.fill`, `repeat`, `ellipsis`, `quote.bubble`, `list.bullet`, `airplay.audio`, `speaker.wave.3.fill` | 12/3/26 |
| Progress | Matches Apple Music (second reference screenshot, 12/3/26). Artwork, title and every button share one vertical centre; the line hangs just below the title row (12/3/26). The middle block has one fixed width (340pt) for every song, with fixed 17pt gaps on both sides (all horizontal spacing cut 30% on 12/3/26: transport 10pt apart, right buttons 13pt, artwork-to-title 7pt, capsule edges 15/17pt); the capsule is exactly as wide as its contents (no stretching with the window); long titles and artists fade out inside it. No loading spinner anywhere in the capsule (Apple Music has none). At rest: a 3pt line (track 30% white, played part 92%) from the artwork's left edge to the right edge of "…". "…" ends the title row, centred on the artwork, its right edge flush with the line's end (third reference screenshot, 12/3/26). On hover: the line keeps its width and thickens to 7pt, the title row and "…" fade out, and elapsed / remaining time ("–1:55") appear above the line where the title was. Click or drag to seek | 12/3/26 |
| Artwork hover | Hovering the capsule's artwork grows it ~14% with a soft shadow (spring animation), darkens it and shows the expand arrows (`arrow.up.left.and.arrow.down.right`); clicking opens the now-playing view (fourth reference screenshot, 12/3/26) | 12/3/26 |
| Now playing: layout | Matches Apple Music (fifth and sixth reference screenshots, 12/3/26). Artwork, title and controls on the left; lyrics or queue as a panel on the right. With no panel open, the left side moves to the centre | 12/3/26 |
| Now playing: left column | Large square artwork (slightly rounded); below it the title (bold) and "Artist — Album" on the next line, with star and "…" as small round glass buttons on the right. A thin progress line with elapsed time, stream quality ("AAC 256" / "AAC 128") centred, and remaining time ("–3:28") underneath. Shuffle, previous, play/pause, next, repeat spread across the artwork's width. No volume here. Star = YouTube Music "Like" | 12/3/26 |
| Now playing: corners | The window keeps its title bar and traffic lights; the top capsules sit just below the title-bar strip (36pt from the top) so the strip stays free for dragging the window. Glass capsules in three corners: top left, close (`xmark`; Esc too); top right, AirPlay, volume slider, speaker; bottom right, lyrics and queue toggles (the active one in a solid white circle) | 12/3/26 |
| Volume | Apple Music's slider: thin 4pt track (25% white), level filled 85% white, 22x13pt white pill knob. A real `NSSlider` with a custom cell, so AppKit does the tracking. The speaker beside it shows one, two or three waves for the level and the slash when silent, switching without animation | 12/3/26 |
| Now playing: pause | When paused, the artwork shrinks a little and the current lyric line dims (spring animation); both return on play | 12/3/26 |
| Now playing: background | A blurred copy of the artwork that drifts slowly behind everything; quiet, so a grey cover stays grey | 12/3/26 |
| Now playing: opening | Covers the whole window and grows out of the capsule; the close button or Esc closes it | 12/3/26 |
| Lyrics | Timed lyrics (line by line, from Musixmatch through YouTube Music's Android client), with plain text as the fallback when a song has no timing. Every line the same large bold size, left aligned, wrapping onto two lines when long. Only the current line is sharp and bright; the others are dimmed and blurred. The whole line lights at once (no word-by-word sweep; we only have line timing). The list scrolls smoothly (spring) so the current line sits just above the middle, following the player's clock ten times a second. 26pt bold; current line 100% white (70% while paused), others 32% and blurred; hovering the panel lifts the blur so you can read ahead; hovering a line gives it a soft highlight and clicking it seeks there. Top and bottom fade out. Credit ("Source: …") at the end. No lyrics: "No lyrics for this song". Nothing (no spinner) while loading | 12/3/26 |
| Material | Real Liquid Glass (`glassEffect`) on macOS 26+; requires building against the macOS 27 SDK (see Package.swift linker note) | 12/3/26 |

## Open
- Typography, spacing scale, materials, corner radii, iconography.
- Track list row design (hover, playing indicator, explicit badge, context menu).
- Home and Explore layouts (shelves, card sizes).
