import AnnouncerCore
import FermiumAPI
import FermiumCore
import Foundation

/// The MCP tools: the same operations as the HTTP API, through Tools.
enum MCPTools {
    static var instructions: String {
        """
        \(Brand.name) gets a person's attention when you need it, even from across the room. \
        announce plays a chime, raises the volume, reads the message aloud with Kokoro, a neural voice on the Mac, and shows it in big type over the screen. \
        Music and videos pause while it plays and resume afterwards. \
        Messages queue and play one after another. \
        Use it for things a person must see now: a long task finished, a question that blocks you, a failure. \
        Keep text short and plain, it is read aloud. title can name you or the project. \
        status shows what's playing and waiting; dismiss and clear_queue stop messages
        """
    }

    struct Spec {
        var name: String
        var title: String
        var description: String
        var properties: [(String, JSONValue)] = []
        var required: [String] = []
        var readOnly = false
        var destructive = false
    }

    static func plain(_ value: JSONValue) -> JSONValue {
        switch value {
        case .object(let pairs):
            .object(pairs.map { key, item in
                if key == "description", case .string(let text) = item { return (key, .string(Copy.lines(text))) }
                return (key, plain(item))
            })
        case .array(let items): .array(items.map(plain))
        default: value
        }
    }

    static func tool(_ spec: Spec) -> MCPTool {
        var schema: [(String, JSONValue)] = [("type", "object"), ("properties", .object(spec.properties)), ("additionalProperties", false)]
        if !spec.required.isEmpty { schema.append(("required", .array(spec.required.map { JSONValue.string($0) }))) }
        let name = spec.name
        return MCPTool(
            name: name, title: spec.title, description: Copy.lines(spec.description), inputSchemaJSON: plain(.object(schema)),
            annotations: MCPToolAnnotations(readOnly: spec.readOnly, destructive: spec.destructive, openWorld: false, repeatsTitle: true)
        ) { arguments in await run(name, arguments) }
    }

    static func run(_ name: String, _ arguments: JSONValue) async -> MCPToolResult {
        let parsed = (try? JSONSerialization.jsonObject(with: Data(arguments.serialized(.foundation).utf8))) as? [String: Any] ?? [:]
        do {
            let (object, _) = try await Tools.call(name, parsed)
            let text = compact(object)
            return MCPToolResult([.text(text)], structured: JSONValue(parsing: text), reportsStatus: true)
        } catch {
            Log.warning(.mcp, "\(name): \(error.code)")
            return .error("\(Copy.lines(error.message)) (\(error.code))")
        }
    }

    static func compact(_ object: Any) -> String {
        let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    static let tools: [MCPTool] = [
        Spec(name: "announce", title: "Announce",
             description: "Gets a person's attention: a chime, then the message read aloud and shown in big type over the screen. Music and videos pause and the volume goes up while it plays, then both come back. Messages queue and never overlap. Replies at once with the message id and how many are ahead",
             properties: [
                 ("text", ["type": "string", "minLength": 1, "maxLength": .number(Double(Announcement.maxText)),
                           "description": "What to say and show. Short and plain reads best"]),
                 ("title", ["type": "string", "maxLength": .number(Double(Announcement.maxTitle)),
                            "description": "A short line above the message, like your name or the project"]),
                 ("voice", ["type": "string", "description": "A Kokoro or Apple voice from list_voices, by id (kokoro:bf_emma or bf_emma) or name (Emma). Default: the voice in Settings, else Kokoro Heart"]),
                 ("volume", ["type": "integer", "minimum": 0, "maximum": 100,
                             "description": "Output volume while it plays, 0 to 100. Raised to this if lower, put back afterwards. Default 70"]),
                 ("duration", ["type": ["number", "string"],
                               "description": "Seconds the overlay stays (1 to 3600) or until_clicked. It stays at least until the voice finishes. Default 10"]),
                 ("flash", ["type": "boolean", "description": "Flash the overlay three times. Default true"]),
                 ("chime", ["type": ["string", "boolean"],
                            "description": "The chime to play first: an id or name from list_chimes, like bell or Glass, or none. true plays the chime in Settings, false none. Default: the chime in Settings"]),
                 ("speak", ["type": "boolean", "description": "Read the message aloud. Default true"]),
                 ("screens", ["type": "string", "enum": ["all", "pointer", "main"],
                              "description": "Where it shows: all (every screen at once), pointer (the screen with the pointer) or main (the screen with the menu bar). Default all"]),
             ],
             required: ["text"]),
        Spec(name: "status", title: "Status",
             description: "The message showing, the ones waiting, the last ones that closed and how, the default voice and the defaults from Settings",
             readOnly: true),
        Spec(name: "list_voices", title: "List voices",
             description: "The voices: Kokoro first, then Apple voices in the Mac's language, then the rest. display_name is how Settings lists each, like Emma (Kokoro, UK). best is the one messages get by default", readOnly: true),
        Spec(name: "list_chimes", title: "List chimes",
             description: "The chimes a message can start with: none, the ones the app makes (Soft, Bell, Triple, Gong, Rise) and the macOS alert sounds, with which one messages get by default", readOnly: true),
        Spec(name: "dismiss", title: "Dismiss",
             description: "Closes the message showing, or takes a waiting one out of the queue by id. The next one starts",
             properties: [("id", ["type": "string", "description": "A message id like a3. Default: the one showing"])], destructive: true),
        Spec(name: "clear_queue", title: "Clear queue", description: "Closes the message showing and drops every waiting one", destructive: true),
    ].map(tool)
}
