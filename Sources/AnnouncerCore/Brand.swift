import Foundation

/// The app's name and ids: the one place to rename it. scripts/build-app.sh reads these lines
/// to fill in Resources/Info.plist, and a test checks the name appears nowhere else in Sources.
public enum Brand {
    public static let name = "Holler"
    public static let bundleID = "com.fermium.holler"
    /// Prefix for environment overrides, like HOLLER_SUPPORT_DIR.
    public static let envPrefix = "HOLLER"
    public static let defaultPort = 47340

    /// Lowercase name for the MCP server and the claude mcp add command.
    public static var slug: String { name.lowercased() }
    /// Where the token lives, as people type it.
    public static var tokenPath: String { "~/Library/Application Support/\(name)/token" }
    public static var logPath: String { "~/Library/Logs/\(name)/\(name).log" }
}
