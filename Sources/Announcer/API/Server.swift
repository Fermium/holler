import AnnouncerCore
import FermiumAPI
import FermiumCore
import Foundation
import os

enum Server {
    static let limits = APILimits(maxBodyBytes: 64 * 1024, maxHeaderBytes: 32 * 1024, requestsPerMinute: 600)

    static func configuration(port: Int, tokenStore: TokenStore) -> APIConfiguration {
        APIConfiguration(
            port: port,
            identity: AppIdentity.kit,
            tokenStore: tokenStore,
            limits: limits,
            description: APISpec.description,
            docs: APIDocs(theme: .graphite, intro: APISpec.intro),
            mcp: MCPConfiguration(
                name: Brand.slug,
                instructions: Copy.lines(MCPTools.instructions),
                tools: MCPTools.tools,
                originPolicy: .allowLoopback,
                idleTimeout: 3600
            )
        )
    }
}

final class Handler: APIHandler {
    private let state = OSAllocatedUnfairLock<APIServerState?>(initialState: nil)

    func attach(_ state: APIServerState) {
        self.state.withLock { $0 = state }
    }

    func handle(_ request: APIRequest, route: Endpoint, params: [String: String]) async -> APIReply {
        var args: [String: Any] = [:]
        for (k, v) in request.query { args[k] = v }
        if !request.body.isEmpty, ["POST", "PUT", "PATCH"].contains(request.method) {
            guard let object = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] else {
                return Self.failure(400, "bad_json", "The body must be a JSON object")
            }
            args.merge(object) { _, new in new }
        }
        let tool = route.mcpTool ?? route.operationID
        if tool == "health" {
            let s = state.withLock { $0?.snapshot } ?? APIServerState.Snapshot()
            return Self.json(["status": "ok", "version": AppIdentity.version, "http": s.http, "mcp": s.mcp, "port": s.port], status: 200)
        }
        for (k, v) in params { args[k] = v }
        do {
            let (object, status) = try await Tools.call(tool, args)
            return Self.json(object, status: status)
        } catch {
            return Self.failure(error.status, error.code, error.message)
        }
    }

    static func failure(_ status: Int, _ code: String, _ message: String) -> APIReply {
        .error(code: code, message: Copy.lines(message), status: status)
    }

    static func json(_ object: Any, status: Int) -> APIReply {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
        return APIReply(status: status, headers: [("Content-Type", "application/json; charset=utf-8")], body: data + Data("\n".utf8))
    }
}
