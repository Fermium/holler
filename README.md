# Holler

Big, loud notifications for AI agents on the Mac. When an agent sends a message, Holler pauses what's playing,
raises the volume, plays a chime, reads the message with the best Apple voice installed and shows it in big type
over the screen. Messages queue one after another. Afterwards the music and the volume come back.

## Build and run

    swift test
    ./scripts/build-app.sh          # build/Holler.app, signed ad hoc
    open build/Holler.app
    open -n -W build/Holler.app --args --snapshots ~/Desktop/holler-shots   # overlay and Settings, rendered offscreen

macOS 26 or later, on fermium-kit (Settings, About, updates, copy rules) and fermium-api (HTTP API, MCP, docs page).

The name lives in `Sources/AnnouncerCore/Brand.swift` only. The build script reads it from there for Info.plist and
the app bundle, and a test fails if the name shows up anywhere else in Sources.

## API

- 127.0.0.1 only, port 47340. HTTP API and MCP server are on by default.
- `Authorization: Bearer <token>`, token in `~/Library/Application Support/Holler/token`. Requests with a non-local Origin are refused.
- Docs at `http://127.0.0.1:47340/`, spec at `/openapi.json`, MCP at `/mcp`.

| Method | Path | MCP tool | What |
|---|---|---|---|
| POST | /v1/announce | announce | Queue a message: text, plus optional title, voice, volume, duration (seconds or until_clicked), flash, chime, speak |
| GET | /v1/status | status | Showing, waiting, recent, default voice and defaults |
| GET | /v1/voices | list_voices | Voices, with display names |
| GET | /v1/chimes | list_chimes | Chimes: none, ours, macOS alert sounds |
| DELETE | /v1/announce/{id} | dismiss | Close the one showing (`current`) or drop a waiting one |
| DELETE | /v1/announce | clear_queue | Close the one showing and drop the rest |
| GET | /v1/health | | Version, switches, port |

    claude mcp add --transport http holler http://127.0.0.1:47340/mcp --header "Authorization: Bearer $(cat ~/Library/Application\ Support/Holler/token)"

## Glama

[![Fermium/holler MCP server](https://glama.ai/mcp/servers/Fermium/holler/badges/score.svg)](https://glama.ai/mcp/servers/Fermium/holler)

The MCP server of Holler is listed on [Glama](https://glama.ai/mcp/servers/Fermium/holler), where you can browse its tools and check its quality score.

## How the sound works

- Music and Spotify are asked over Apple Events whether they're playing (macOS asks once for each), and only paused and resumed if they were.
- Browsers and video players: CoreAudio shows which apps are sending sound; if one is, Holler sends the system Now Playing pause, and play afterwards.
- The volume goes up to the level in Settings (70% by default), never down, and comes back afterwards unless someone changed it meanwhile. Muted output is unmuted for the message.
- Chimes: None; five of our own drawn in code (`AnnouncerCore/Chimes.swift`): Soft (the default, two bell notes), Bell, Triple, Gong and Rise; and the macOS alert sounds, read from /System/Library/Sounds at run time and never copied. `--chime-samples <dir>` writes ours to WAV files with measurements, without playing them.
- The voice is Kokoro-82M on Core ML (Apache 2.0), inside the app: `scripts/fetch-kokoro.sh` downloads the pinned models
  (checked by SHA-256) and the build copies them, English voices only, into `Contents/Resources/Kokoro`. Heart is the default.
  Apple voices stay selectable and take over if Kokoro can't load.
- `open -n -W build/Holler.app --args --kokoro-sample out.wav [voice]` times Kokoro and writes a sample without playing it.
