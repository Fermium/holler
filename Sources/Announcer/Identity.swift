import AnnouncerCore
import FermiumCore
import Foundation

enum AppIdentity {
    static var bundleID: String { Brand.bundleID }
    static var appName: String { Brand.name }
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1" }

    static var kit: FermiumCore.AppIdentity {
        FermiumCore.AppIdentity(bundleID: bundleID, name: appName, folderName: appName, version: version,
                                build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0")
    }
}

enum AppPaths {
    static var kit: FermiumCore.AppPaths { FermiumCore.AppPaths(identity: AppIdentity.kit, envPrefix: Brand.envPrefix) }

    static var support: URL { kit.support }
    static var token: URL { kit.token }
    static var serverInfo: URL { kit.support.appendingPathComponent("server.json") }
    static var logFile: URL { kit.logFile }
}

enum Log {
    enum Category: String, CaseIterable, Sendable {
        case app, queue, audio, overlay, api, mcp
    }

    private static let configured: Void = AppLog.configure(identity: AppIdentity.kit, categories: Category.allCases.map(\.rawValue),
                                                           paths: AppPaths.kit)

    static func debug(_ c: Category, _ message: @autoclosure () -> String) { _ = configured; AppLog.debug(c.rawValue, message()) }
    static func info(_ c: Category, _ message: @autoclosure () -> String) { _ = configured; AppLog.info(c.rawValue, message()) }
    static func warning(_ c: Category, _ message: @autoclosure () -> String) { _ = configured; AppLog.warning(c.rawValue, message()) }
    static func error(_ c: Category, _ message: @autoclosure () -> String) { _ = configured; AppLog.error(c.rawValue, message()) }
}
