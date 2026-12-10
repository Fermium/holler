import AnnouncerCore
import Foundation

/// Every operation, shared by the HTTP API and the MCP tools so both behave the same.
enum Tools {
    /// JSON from JSONSerialization, carried across actors. Never mutated after it's made.
    struct Box: @unchecked Sendable {
        let object: [String: Any]
    }

    static func call(_ name: String, _ args: [String: Any]) async throws(AnnounceError) -> (json: [String: Any], status: Int) {
        let input = Box(object: args)
        let result: Result<(Box, Int), AnnounceError> = await MainActor.run {
            do throws(AnnounceError) {
                let (json, status) = try run(name, input.object)
                return .success((Box(object: json), status))
            } catch {
                return .failure(error)
            }
        }
        let (box, status) = try result.get()
        return (box.object, status)
    }

    @MainActor
    private static func run(_ name: String, _ args: [String: Any]) throws(AnnounceError) -> ([String: Any], Int) {
        let announcer = Announcer.shared
        switch name {
        case "announce":
            let (a, position) = try announcer.announce(try AnnouncementParser.parse(args))
            var o = announcer.json(a, state: "queued")
            o["ahead"] = position
            return (o, 202)
        case "status":
            return (announcer.status(), 200)
        case "list_voices":
            return (Announcer.voicesJSON(), 200)
        case "list_chimes":
            return (Announcer.chimesJSON(), 200)
        case "dismiss":
            let id = (args["id"] as? String)?.trimmingCharacters(in: .whitespaces).lowercased() ?? "current"
            if id == "current" || id.isEmpty {
                guard let gone = announcer.dismissCurrent() else { throw AnnounceError(404, "nothing_showing", "No message is showing") }
                return (["dismissed": [gone], "waiting": announcer.queue.waiting.count], 200)
            }
            let gone = try announcer.remove(id)
            return (["dismissed": [gone], "waiting": announcer.queue.waiting.count], 200)
        case "clear_queue":
            return (["dismissed": announcer.clear(), "waiting": 0], 200)
        default:
            throw AnnounceError(404, "no_tool", "No operation called \(name)")
        }
    }
}
