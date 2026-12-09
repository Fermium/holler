import AnnouncerCore
import AppKit
import FermiumAPI
import FermiumCore
import Foundation

@MainActor
final class APIController {
    static let shared = APIController()
    static var defaultPort: Int { Brand.defaultPort }
    static let validPorts = 1024...65535

    enum Status: Equatable {
        case off
        case starting
        case running(port: Int)
        case failed(String)
    }

    private enum Key {
        static let http = "apiHTTPEnabled", mcp = "apiMCPEnabled", port = "apiPort"
    }

    private(set) var status: Status = .off
    private(set) var token: String
    private let defaults = UserDefaults.standard
    private var server: APIServer?
    private var serverPort = 0
    private var stopping: Task<Void, Never>?
    var onChange: (() -> Void)?

    /// Both on by default: agents can only reach the app through them. Localhost and the token guard them.
    private init() {
        defaults.register(defaults: [Key.http: true, Key.mcp: true])
        token = Self.loadOrCreateToken()
    }

    var httpEnabled: Bool {
        get { defaults.bool(forKey: Key.http) }
        set { defaults.set(newValue, forKey: Key.http); Log.info(.api, "HTTP API \(newValue ? "on" : "off")"); apply() }
    }

    var mcpEnabled: Bool {
        get { defaults.bool(forKey: Key.mcp) }
        set { defaults.set(newValue, forKey: Key.mcp); Log.info(.api, "MCP server \(newValue ? "on" : "off")"); apply() }
    }

    var port: Int {
        get {
            let saved = defaults.integer(forKey: Key.port)
            return Self.validPorts.contains(saved) ? saved : Self.defaultPort
        }
        set {
            guard Self.validPorts.contains(newValue), newValue != port else { return }
            defaults.set(newValue, forKey: Key.port)
            Log.info(.api, "port set to \(newValue)")
            apply()
        }
    }

    func apply() {
        let http = httpEnabled, mcp = mcpEnabled, port = port, token = token
        let wanted = http || mcp
        if let running = server, !wanted || serverPort != port {
            stopServer(running)
            server = nil
            status = .off
            Self.removeServerInfo()
        }
        server?.state.update { $0.http = http; $0.mcp = mcp; $0.token = token }
        if wanted && server == nil {
            start(port: port)
        } else if wanted, case .running(let p) = status {
            Self.writeServerInfo(port: p, http: http, mcp: mcp, tokenPath: AppPaths.token.path)
        }
        onChange?()
    }

    func stop() {
        if let running = server { stopServer(running) }
        server = nil
        Self.removeServerInfo()
    }

    private func stopServer(_ running: APIServer) {
        let previous = stopping
        stopping = Task {
            await previous?.value
            await running.stop()
        }
    }

    private func start(port: Int) {
        status = .starting
        let handler = Handler()
        let server = APIServer(configuration: Server.configuration(port: port, tokenStore: TokenStore(url: AppPaths.token)), handler: handler)
        handler.attach(server.state)
        server.state.update { [http = httpEnabled, mcp = mcpEnabled, token] in $0.http = http; $0.mcp = mcp; $0.token = token }
        self.server = server
        serverPort = port
        let waiting = stopping
        Task { @MainActor in
            await waiting?.value
            do {
                let bound = try await server.start()
                APIController.shared.didStart(server: server, port: bound)
            } catch {
                APIController.shared.didFail(server: server, port: port, error: error)
            }
        }
    }

    private func didStart(server started: APIServer, port: Int) {
        guard server === started else { return }
        status = .running(port: port)
        Self.writeServerInfo(port: port, http: httpEnabled, mcp: mcpEnabled, tokenPath: AppPaths.token.path)
        Log.info(.api, "listening on 127.0.0.1:\(port)")
        onChange?()
    }

    private func didFail(server failed: APIServer, port: Int, error: Error) {
        guard server === failed else { return }
        stopServer(failed)
        server = nil
        let text = "\(error)".contains("Address already in use") || "\(error)".contains("EADDRINUSE")
            ? "Port \(port) is in use" : "Can't listen on port \(port)"
        status = .failed(text)
        Self.removeServerInfo()
        Log.error(.api, "\(text): \(error)")
        onChange?()
    }

    func regenerateToken() {
        if let server {
            token = server.rotateToken()
        } else {
            token = Self.regenerateToken()
        }
        onChange?()
    }

    static var mcpCommand: String {
        "claude mcp add --transport http \(Brand.slug) http://127.0.0.1:\(shared.port)/mcp --header \"Authorization: Bearer \(shared.token)\""
    }

    static func loadOrCreateToken() -> String {
        TokenStore(url: AppPaths.token).load()
    }

    @discardableResult
    static func regenerateToken() -> String {
        TokenStore(url: AppPaths.token).rotate()
    }

    static func writeServerInfo(port: Int, http: Bool, mcp: Bool, tokenPath: String) {
        let info: [String: Any] = [
            "port": port, "pid": Int(ProcessInfo.processInfo.processIdentifier), "http": http, "mcp": mcp,
            "url": "http://127.0.0.1:\(port)", "mcpURL": "http://127.0.0.1:\(port)/mcp",
            "tokenPath": tokenPath, "version": AppIdentity.version,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return }
        writePrivate(data, to: AppPaths.serverInfo)
    }

    static func removeServerInfo() {
        try? FileManager.default.removeItem(at: AppPaths.serverInfo)
    }

    static func writePrivate(_ data: Data, to url: URL) {
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let temp = folder.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            Log.error(.api, "can't write \(url.path)")
            return
        }
        if rename(temp.path, url.path) != 0 {
            Log.error(.api, "can't save \(url.path): \(String(cString: strerror(errno)))")
            try? FileManager.default.removeItem(at: temp)
        }
    }
}
