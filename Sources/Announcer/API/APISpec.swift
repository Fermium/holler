import AnnouncerCore
import FermiumAPI
import FermiumCore
import Foundation

/// The HTTP API as OpenAPI 3.1: the docs page, openapi.json and the routes all come from this.
enum APISpec {
    static let pathExamples = ["id": "current"]

    static func entry(_ method: String, _ path: String, tool: String, id: String? = nil, tag: String, summary: String, detail: String,
                      body: String? = nil, status: Int = 200, response: Schema, errors: [Int] = [], example: String? = nil,
                      mcp: Bool = true) -> FermiumAPI.Endpoint {
        let parameters = path.split(separator: "/").filter { $0.hasPrefix("{") }.map { String($0.dropFirst().dropLast()) }.map {
            Parameter(name: $0, location: .path, required: true, schema: .string(), example: pathExamples[$0],
                      description: "A message id, like a3, or current for the one showing")
        }
        var responses = [Response(status: status, description: summary, content: [Content(mediaType: "application/json", schema: response)])]
        responses += errors.map { Response.shared($0) }
        let content = body.map { [Content(mediaType: "application/json", schema: .ref($0), example: example.flatMap { JSONValue(parsing: $0) })] } ?? []
        return FermiumAPI.Endpoint(verb: Verb(rawValue: method)!, path: path, operationID: id ?? tool, tag: tag, summary: summary, detail: detail,
                                   parameters: parameters, body: content, bodyRequired: body != nil, responses: responses,
                                   mcpTool: mcp ? tool : nil)
    }

    static let flags: [Field] = [
        Field("flash", .boolean("Flash the overlay three times to catch the eye. Default from Settings (on)")),
        Field("chime", .string("The chime to play first: an id or name from GET /v1/chimes, like bell or Glass, or none. true plays the chime in Settings and false plays none. Default from Settings (Soft)")),
        Field("speak", .boolean("Read the message aloud. Default from Settings (on)")),
        Field("screens", .string("Where it shows: all (every screen at once), pointer (the screen with the pointer) or main (the screen with the menu bar). Default from Settings (all)", values: ["all", "pointer", "main"])),
    ]

    static let message: [Field] = [
        Field("id", .string("Like a3"), required: true),
        Field("text", .string(), required: true),
        Field("title", .string(nullable: true), required: true),
        Field("state", .string("queued on the reply to POST, then waiting, showing, finished, clicked, dismissed or cleared",
                               values: ["queued", "waiting", "showing", "finished", "clicked", "dismissed", "cleared"]), required: true),
        Field("created_at", .string(format: "date-time"), required: true),
        Field("voice", .string("As the request gave it")),
        Field("volume", .integer("As the request gave it", min: 0, max: 100)),
        Field("duration", .secondsOrWord("As the request gave it", word: "until_clicked")),
    ] + flags + [
        Field("started_at", .string("While it shows", format: "date-time")),
        Field("closes_in", .integer("Seconds until it closes, while it shows. Absent when it waits for a click")),
        Field("closed_at", .string("In recent", format: "date-time")),
        Field("ahead", .integer("On the reply to POST: how many messages show before this one")),
    ]

    static let voice: [Field] = [
        Field("name", .string("The voice's own name, like Heart (Kokoro) or Zoe (Premium)"), required: true),
        Field("display_name", .string("How Settings lists it: the name, then the source, and the region and quality where they matter, like Emma (Kokoro, UK), Daniel (Apple, UK) or Ava (Apple, US, Premium)"), required: true),
        Field("id", .string("Like kokoro:af_heart, or an Apple voice identifier"), required: true),
        Field("language", .string("Like en-GB"), required: true),
        Field("quality", .string("neural is Kokoro, which ships inside the app", values: ["neural", "premium", "enhanced", "standard"]), required: true),
        Field("engine", .string(values: ["kokoro", "apple"]), required: true),
    ]

    static let components: [(String, Schema)] = [
        ("Health", .object([
            Field("status", .string("Always ok", values: ["ok"]), required: true),
            Field("version", .string("App version"), required: true),
            Field("http", .boolean("HTTP API is on"), required: true),
            Field("mcp", .boolean("MCP server is on"), required: true),
            Field("port", .integer(), required: true),
        ])),
        ("Error", .object([
            Field("error", .object([
                Field("code", .string("A stable code, like text_required or queue_full"), required: true),
                Field("message", .string("What went wrong and what to do"), required: true),
            ]), required: true),
        ])),
        ("Announce", .object([
            Field("text", .string("What to say and show, up to \(Announcement.maxText) characters"), required: true),
            Field("title", .string("A short line above the message, like the agent or project name, up to \(Announcement.maxTitle) characters")),
            Field("voice", .string("A Kokoro or Apple voice from GET /v1/voices, by id (kokoro:bf_emma, or just bf_emma) or name (Emma). Default: the voice in Settings, else Kokoro Heart")),
            Field("volume", .integer("Output volume while it plays, 0 to 100. The volume goes up to this if it's lower and comes back afterwards. Default from Settings (70)", min: 0, max: 100)),
            Field("duration", .secondsOrWord("Seconds the overlay stays, 1 to 3600, or until_clicked. It stays at least until the voice finishes. Default from Settings (10)", word: "until_clicked")),
        ] + flags, "Only text is required")),
        ("Message", .object(message)),
        ("Status", .object([
            Field("state", .string(values: ["idle", "showing"]), required: true),
            Field("current", .ref("Message", "The message showing, or null"), required: true),
            Field("waiting", .array(.ref("Message"), "Next first"), required: true),
            Field("recent", .array(.ref("Message"), "The last 20 that closed, newest first, with how they closed"), required: true),
            Field("voice", .ref("Voice", "The voice messages get by default, or null when none is installed"), required: true),
            Field("defaults", .ref("Defaults"), required: true),
            Field("version", .string(), required: true),
        ])),
        ("Defaults", .object([
            Field("volume", .integer(min: 0, max: 100), required: true),
            Field("duration", .secondsOrWord(word: "until_clicked"), required: true),
            Field("flash", .boolean(), required: true),
            Field("chime", .string("The chime id, or none"), required: true),
            Field("speak", .boolean(), required: true),
            Field("screens", .string("Where the overlay shows: every screen, the screen with the pointer, or the main screen", values: ["all", "pointer", "main"]), required: true),
            Field("pause_media", .boolean("Music and videos pause while messages play"), required: true),
        ], "What a message gets for each field it leaves out. People change these in Settings")),
        ("Voice", .object(voice)),
        ("VoiceList", .object([
            Field("language", .string("The Mac's first language; voices are picked for it"), required: true),
            Field("best", .string("The display name of the voice messages get by default", nullable: true), required: true),
            Field("voices", .array(.ref("Voice"), "Kokoro first, then Apple voices in the Mac's language, then the rest; each by region, then name"), required: true),
        ])),
        ("Chime", .object([
            Field("id", .string("Like soft, bell or macos:glass"), required: true),
            Field("name", .string("Like Bell or Glass"), required: true),
            Field("display_name", .string("How Settings lists it: ours plainly, macOS sounds as Glass (macOS)"), required: true),
            Field("source", .string("none, ours, or a macOS alert sound read from /System/Library/Sounds", values: ["none", "original", "macos"]), required: true),
        ])),
        ("ChimeList", .object([
            Field("default", .string("The chime messages get when they don't name one"), required: true),
            Field("chimes", .array(.ref("Chime"), "None, then ours, then the macOS alert sounds"), required: true),
        ])),
        ("Dismissed", .object([
            Field("dismissed", .array(.string(), "Ids of the messages that went"), required: true),
            Field("waiting", .integer("Messages still waiting"), required: true),
        ])),
    ]

    static let endpoints: [FermiumAPI.Endpoint] = [
        entry("GET", "/v1/health", tool: "health", tag: "Status", summary: "Check the server",
              detail: "Returns the version, the switches and the port", response: .ref("Health"), mcp: false),
        entry("POST", "/v1/announce", tool: "announce", tag: "Messages", summary: "Announce a message",
              detail: "Queues a message. When its turn comes, music and videos pause, the volume goes up, a chime plays, a voice reads it and it shows big on screen. Messages play one after another, never on top of each other. Replies at once with the message's id and how many are ahead",
              body: "Announce", status: 202, response: .ref("Message"), errors: [400, 429],
              example: #"{"title": "Build 412", "text": "All tests passed, ready to ship", "duration": 20}"#),
        entry("GET", "/v1/status", tool: "status", tag: "Status", summary: "Get the status",
              detail: "Returns the message showing, the ones waiting, the last ones that closed and the defaults", response: .ref("Status")),
        entry("GET", "/v1/voices", tool: "list_voices", tag: "Status", summary: "List voices",
              detail: "Returns the voices: Kokoro, the neural voice inside the app, first, then the Apple voices installed, each with the display name Settings shows. Apple voices speak if Kokoro can't",
              response: .ref("VoiceList")),
        entry("GET", "/v1/chimes", tool: "list_chimes", tag: "Status", summary: "List chimes",
              detail: "Returns the chimes a message can start with: none, the ones the app makes, and the macOS alert sounds on this Mac", response: .ref("ChimeList")),
        entry("DELETE", "/v1/announce/{id}", tool: "dismiss", tag: "Messages", summary: "Dismiss a message",
              detail: "Closes the message showing (current) or takes a waiting one out of the queue. The next one starts", response: .ref("Dismissed"),
              errors: [404]),
        entry("DELETE", "/v1/announce", tool: "clear_queue", tag: "Messages", summary: "Clear the queue",
              detail: "Closes the message showing and drops every waiting one", response: .ref("Dismissed")),
    ]

    static var description: APIDescription {
        APIDescription(
            title: "\(Brand.name) API",
            version: "0.1",
            summary: "\(Brand.name) makes messages from agents loud: a chime, a voice and big type on screen. Send the token from \(Brand.tokenPath) as a bearer token. MCP clients connect to /mcp with the same token and get the same operations as tools; x-mcp-tool names each one",
            tokenPath: Brand.tokenPath,
            bearerDescription: "The token in \(Brand.tokenPath)",
            license: License(name: "MIT", identifier: "MIT"),
            serverNote: "This Mac only",
            endpoints: endpoints,
            components: components,
            responseComponents: [
                ResponseComponent(code: 400, description: "The request is wrong"),
                ResponseComponent(code: 401, description: "Missing or wrong token"),
                ResponseComponent(code: 403, description: "Not allowed"),
                ResponseComponent(code: 404, description: "Not found"),
                ResponseComponent(code: 429, description: "Too many requests or too many messages waiting; Retry-After says when to try again"),
            ],
            commonResponses: [401, 429],
            pathExamples: pathExamples,
            jsonStyle: .foundation,
            copyRule: { Copy.lines($0) }
        )
    }

    static func intro(port: Int) -> String {
        let base = "http://127.0.0.1:\(port)"
        let token = Brand.tokenPath.replacingOccurrences(of: " ", with: "\\ ")
        return #"""
        <p class="lede">Version \#(AppIdentity.version) on <code>\#(base)</code>, this Mac only</p>
        <p>Send the token from <code>\#(Brand.tokenPath)</code> with every request:</p>
        <pre>curl -s -X POST -H "Authorization: Bearer $(cat \#(token))" \
          -H "Content-Type: application/json" \
          -d '{"text": "The deploy finished"}' \#(base)/v1/announce</pre>
        <p>MCP clients connect to <code>\#(base)/mcp</code> with the same token and get the same operations as tools</p>
        <p>\#(Brand.name) refuses requests with an <code>Origin</code> header, so web pages can't call it</p>
        <p>This page and <a href="/openapi.json">openapi.json</a> need no token</p>
        """#
    }
}
