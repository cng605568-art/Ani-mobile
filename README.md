# Ani

An `ani-cli` inspired anime player for Android and iOS, written in Flutter.

The idea is `ani-cli`'s feel on a phone: open the app and you're watching within
about two seconds, you never pick a server by hand, and playback runs on real
`libmpv`. The UI is a quiet monochrome layout with one accent colour.

## Download

Every push to `main` builds a rolling **Nightly** pre-release:
[Releases → nightly](https://github.com/cng605568-art/Ani-mobile/releases/tag/nightly)

| File | For |
| --- | --- |
| `Ani-android-arm64-v8a.apk` | Almost every modern Android phone |
| `Ani-android-armeabi-v7a.apk` | Older 32-bit phones |
| `Ani-android-x86_64.apk` | Emulators / Chromebooks |
| `Ani-ios-unsigned.ipa` | iOS sideloading (sign with AltStore, SideStore or Sideloadly) |

Tags like `v0.2.0` publish a regular release with the same files.

## What it does

- **Instant start.** AniList metadata loads on its own while streams resolve in
  parallel. The details screen pre-resolves the episode you are most likely to
  play, and the player pre-resolves the next one at 80%.
- **Silent auto-failover.** Every enabled provider is queried at once. Each URL is
  checked live (HLS manifest fetch or HEAD/range probe) and timed, and candidates
  are ranked by your preferred quality, then provider priority, then latency.
  If the active stream errors or stalls for longer than the configured timeout
  (5 s by default), the player switches to the next candidate at the same
  timestamp. A manual quality/source menu exists, but you never need it.
- **Hot-updatable providers.** Provider rules live in
  [`assets/config/providers.json`](assets/config/providers.json). Installed apps
  fetch the copy on `main` in the background (stale-while-revalidate), so editing
  that file on GitHub updates every install without a rebuild. The URL can be
  changed in Settings.
- **Native `libmpv` playback** through `media_kit`: HLS and MP4, per-source
  `Referer`/`User-Agent` headers, and a **200% software gain boost** (`volume-max`
  is raised to 200).
- **Instant Resume (`ani-cli -c`).** With the toggle on (Home or Settings), a cold
  launch skips Home and opens the player at the exact second you stopped. A
  `← BROWSE` chip takes you back.
- **Commute Mode.** *CACHE NEXT 3* on any details page downloads the next three
  episodes in the background with `dio`. HLS is mirrored locally (variant,
  separate audio rendition, segments, init sections and AES keys, with playlists
  rewritten), so it plays offline. Once you've watched 90% of a cached
  episode, its files are deleted when you leave it.
- **AniSkip.** `SKIP OP →` / `SKIP ED →` appear during community-marked windows,
  shown as segments on the scrub bar, with optional auto-skip. **Auto-next** runs
  a three-second countdown you can cancel.
- **Player gestures:** tap toggles controls, double-tap left/right seeks ±10 s,
  vertical drag sets volume 0–200%, and horizontal drag scrubs with a preview.

## Design system

- OLED `#000000` canvas, surfaces `#0B0B0C` / `#141416`, **1px `#222226` hairlines**
  instead of shadows, `elevation: 0` everywhere.
- Text is `#F4F4F6` and metadata is `#7E7E8A`. One accent, **Electric Vermilion
  `#FF3B30`** or **Acid Lime `#CCFF00`** (chosen in Settings), is used only for
  playback progress, live status dots and primary play buttons.
- **Plus Jakarta Sans** (titles tracked at −0.4) and **JetBrains Mono with tabular
  figures** for `EP 01`, `14:22 / 23:40`, `1080P`, and bitrates.
- 4–6px radii, no pill blobs, no bottom navigation, no emoji. All icons are
  Lucide at a 1.5px stroke (`lucide_icons_flutter`, `LucideIcons300`).
- Two home layouts: **Cinema Grid** and a dense **TUI Compact List**.
- Haptics on episode selection, quality/source switches and skip taps.

## Architecture

```
lib/
├── core/
│   ├── constants/   endpoints, palette, HTTP defaults
│   ├── network/     Dio clients, reachability prober, HLS parser, errors
│   ├── router/      go_router (+ Instant Resume initial route)
│   ├── storage/     settings, watch history, offline cache + HLS/MP4 downloader
│   ├── theme/       anti-slop theme, type scale
│   ├── utils/       formatting
│   └── widgets/     hairline primitives, buttons, switch, poster
├── data/
│   ├── models/      AnimeModel, EpisodeModel, StreamSource, WatchProgress, CachedEpisode, SkipInterval
│   ├── anilist/     GraphQL client, queries, Riverpod providers
│   ├── aniskip/     OP/ED timestamps
│   └── providers/   StreamProvider, ProviderOrchestrator, validator, config loader,
│                    miruro/ (Miruro scraper), sample/ (demo provider),
│                    template/ (rules-driven provider)
└── features/
    ├── home/        top bar, Instant Resume card, Continue Watching, grid / TUI list
    ├── search/      debounced search, SUB/DUB + format chips, recent queries
    ├── details/     editorial header, CACHE NEXT 3, tabular episode list
    ├── player/      PlaybackController (failover, stall watchdog, skips, auto-next) + UI
    └── settings/    quality, Commute Mode, accent, provider config
```

Metadata (AniList), stream resolution (`ProviderOrchestrator`) and playback
(`media_kit`) are fully decoupled: the player only ever receives a validated
`StreamSource` with its URL, headers and optional bitrate cap.

## Providers

The bundled config's primary provider is **`miruro`**, which resolves streams
straight from Miruro's pages with the same two steps as ani-cli: search by
title and match the AniList id, then read the episode page's servers, headers
and subtitles. Every server becomes its own candidate, so failover moves to the
next host on its own.

The **sample providers** are still in the config but disabled. They serve
openly licensed test streams (Blender Foundation open movies and vendor test
assets from Mux, Unified Streaming, Apple and W3C) for every episode; set
`"enabled": true` on them to exercise the pipeline without a real source. A
deliberately dead mirror shows silent failover in action: open the sources
menu in the player to see it listed under *Unavailable*.

### Config schema

```jsonc
{
  "version": 2,
  "playback": { "stallTimeoutSeconds": 5 },
  "providers": [
    {
      "id": "my-source",          // unique
      "type": "template",         // "miruro" | "template" | "demo" | your own type
      "name": "MY SOURCE",        // label shown in the player
      "priority": 10,             // lower wins ties
      "enabled": true,
      "params": { }
    }
  ]
}
```

**`miruro` params:** `baseUrl` (default `https://miruro.cx`; change it here
when the site moves domains) and `headers` (extra headers for Miruro's own
pages). Stream headers (`Referer`/`Origin`) come from each server.

**`demo` params:** `streams: [{url, kind: "hls"|"mp4", height?, label?, headers?}]`,
`rotate` (episode N gets stream N mod count), `headers`.

**`template` params:** a rules-driven provider with no code. URLs accept
`{anilistId}`, `{malId}`, `{episode}`, `{translation}` (`sub`/`dub`), `{query}` /
`{title}` and `{showId}`:

```jsonc
"params": {
  "headers": { "Referer": "https://example.com/" },
  "search": {                                   // optional: find the source's own id
    "url": "https://example.com/api/search?q={query}",
    "listPath": "results", "idField": "id", "titleField": "title"
    // or "regex": "/show/(\\d+)"
  },
  "episode": {
    "url": "https://example.com/api/episode/{showId}/{episode}?lang={translation}",
    "listPath": "sources", "urlField": "url", "qualityField": "quality", "kindField": "type"
    // or "regex": "https?://[^\"'\\s]+\\.m3u8[^\"'\\s]*"
  }
}
```

**New provider types in code:** subclass `StreamProvider`
(`lib/data/providers/stream_provider.dart`), return candidate `StreamSource`s
from `resolve()`, and register the type in `buildStreamProvider()`
(`provider_orchestrator.dart`). Validation, ranking, failover and caching
apply to it automatically.

## Building

The `android/` and `ios/` folders are generated from the pinned Flutter version's
templates and then customised (permissions, ATS/cleartext for HLS mirrors, app
name, black launch screens, icons) by an idempotent script:

```bash
bash tool/scaffold_platforms.sh   # flutter create (missing files only) + tool/patch_platforms.py
flutter pub get
flutter run
```

CI (`.github/workflows/build.yml`) runs analysis and unit tests, builds split
APKs on Ubuntu and an unsigned IPA on macOS, then publishes the release.

### Optional: stable Android signing

Without secrets, APKs are signed with the CI runner's throwaway debug key, so you
have to uninstall before installing a newer build. To sign every build with your
own key, add these repository secrets:

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | `base64 -w0 release.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | keystore password |
| `ANDROID_KEY_ALIAS` | optional (the first key in the keystore is used otherwise) |
| `ANDROID_KEY_PASSWORD` | optional (defaults to the keystore password) |

Icons are rendered by `tool/gen_icons.py` (Pillow) into `assets/branding/`.

## Credits

Metadata from [AniList](https://anilist.co). Skip times from
[AniSkip](https://aniskip.com). Playback by [media_kit](https://github.com/media-kit/media-kit)
/ libmpv. Inspired by [ani-cli](https://github.com/pystardust/ani-cli).
