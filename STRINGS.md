# User-facing strings

Every string people or agents see, as shipped in 0.1.0. `{name}` is Brand.name (Holler).

## Menu bar
- Quiet
- Playing a message
- Playing a message · {n} waiting
- Send Test Message
- Dismiss Message
- Clear Queue
- HTTP API
- MCP Server
- Server off · Starting… · Listening on 127.0.0.1:{port} · Port {port} is in use · Can't listen on port {port}
- Copy Token
- Copy MCP Command
- Settings…
- Quit {name}

## Overlay
- {n} more
- Click to dismiss (shown when a message waits for a click; also the VoiceOver hint)
- Test message: title "Test", text "This is how messages from your agents look and sound"

## Settings, General
- Tab: General
- Overlay
- Show on: All screens · Screen with the pointer · Main screen
- Show for: 5 seconds · 10 seconds · 20 seconds · 30 seconds · 1 minute · Until clicked · {n} seconds
- Flash to get attention
- A click on any screen dismisses a message
- Agents can set their own time, flash and screens
- Start at login
- macOS refused: {reason}

## Settings, Sound
- Tab: Sound
- Volume · {n}%
- Chime (section header)
- Chime list rows: None · Soft · Bell · Triple · Gong · Rise · {macOS sound} (macOS), like Glass (macOS) or Submarine (macOS)
- Preview · Stop (icon button tooltips on chime rows)
- Pause music and videos
- The volume goes up to this while a message plays, then comes back
- Send a test message (row and icon button tooltip)
- It pauses music and raises the volume like a real one

## Settings, Voice
- Tab: Voice
- Read messages aloud
- Voice list rows: {name} ({source}, {region}) and, for Apple's better voices, ({source}, {region}, Premium) or ({source}, {region}, Enhanced); like Heart (Kokoro, US), Emma (Kokoro, UK), Daniel (Apple, UK), Samantha (Apple, US), Ava (Apple, US, Premium). Sources: Kokoro, Apple. Regions: UK for Great Britain, else the country code (US, AU, IE, IN, ZA)
- Preview · Stop (icon button tooltips)
- Preview line, spoken: Build finished. Three tests failed
- No premium voice installed (shown only when Kokoro can't load and no premium or enhanced Apple voice is installed)
- Download one in Spoken Content, under System Voice, Manage Voices
- Open Spoken Content settings (icon button tooltip)
- Agents can pick another voice for a message

## Settings, API
- Tab: API
- HTTP API
- MCP server
- Port
- Status: Off · Starting… · Listening on 127.0.0.1:{port} · Port {port} is in use · Can't listen on port {port}
- Open API docs (icon button tooltip)
- {name} listens on 127.0.0.1 only
- Token
- Show token · Hide token · Copy token · New token (icon button tooltips)
- Claude Code
- Copy MCP command (icon button tooltip)
- Clients send the token as Authorization: Bearer
- It’s also in ~/Library/Application Support/{name}/token

## Settings, About (FermiumUI AboutView)
- Tab: About
- Loud messages from your agents
- Licence list adds Kokoro-82M, kokoro-coreml, swift-bart-g2p and MisakiSwift, each Apache 2.0
- Version {version} ({build}), Check for updates automatically, Install updates automatically, Check for Updates…, © 2026 Fermium Ltd, Company number 12425065, Licence, Done, Built with these open source packages (from fermium-kit)

## System prompt (Info.plist)
- {name} pauses Music and Spotify while it reads a message, then plays them again

## API and MCP errors
- text is required · text is empty · text must be a string · text is longer than 1000 characters
- title must be a string · title is longer than 120 characters
- voice must be a string, like a name from GET /v1/voices
- No voice called {voice} is installed; GET /v1/voices lists them
- API docs and MCP: voice field: A Kokoro or Apple voice from GET /v1/voices, by id (kokoro:bf_emma, or just bf_emma) or name (Emma). Default: the voice in Settings, else Kokoro Heart
- API docs: Returns the voices, best first: Kokoro, the neural voice inside the app, then the Apple voices installed. Apple voices speak if Kokoro can't
- Voice quality: neural is Kokoro, which ships inside the app
- API docs: display_name: How Settings lists it: the name, then the source, and the region and quality where they matter, like Emma (Kokoro, UK), Daniel (Apple, UK) or Ava (Apple, US, Premium)
- API docs: best: The display name of the voice messages get by default
- MCP list_voices: The voices: Kokoro first, then Apple voices in the Mac's language, then the rest. display_name is how Settings lists each, like Emma (Kokoro, UK). best is the one messages get by default
- volume must be a number from 0 to 100
- duration must be seconds from 1 to 3600, or until_clicked
- {field} must be true or false
- screens must be all, pointer or main
- chime must be a chime from GET /v1/chimes, none, true or false
- No chime called {chime}; GET /v1/chimes lists them
- API docs and MCP: chime field: The chime to play first: an id or name from GET /v1/chimes, like bell or Glass, or none. true plays the chime in Settings and false plays none. Default from Settings (Soft)
- API docs: List chimes: Returns the chimes a message can start with: none, the ones the app makes, and the macOS alert sounds on this Mac
- API docs: Chime fields: Like soft, bell or macos:glass · Like Bell or Glass · How Settings lists it: ours plainly, macOS sounds as Glass (macOS) · none, ours, or a macOS alert sound read from /System/Library/Sounds · The chime messages get when they don't name one · None, then ours, then the macOS alert sounds
- MCP list_chimes: The chimes a message can start with: none, the ones the app makes (Soft, Bell, Triple, Gong, Rise) and the macOS alert sounds, with which one messages get by default
- API docs and MCP: screens field: Where it shows: all (every screen at once), pointer (the screen with the pointer) or main (the screen with the menu bar). Default from Settings (all)
- {field} isn't a field; the fields are chime, duration, flash, speak, text, title, voice, volume
- The body must be a JSON object
- 50 messages are already waiting; try again later or clear the queue
- No message is showing
- No waiting or showing message has id {id}
- From fermium-api: Send the token from ~/Library/Application Support/{name}/token as a bearer token · Requests from web pages aren't allowed · Only this Mac can connect · Host must be 127.0.0.1:{port}

The API docs page, openapi.json and the MCP tool descriptions are in Sources/Announcer/API/APISpec.swift and MCPTools.swift.
