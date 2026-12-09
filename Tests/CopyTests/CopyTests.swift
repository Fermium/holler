import FermiumTesting
import Foundation
import Testing

@Suite struct CopyTests {
    static var sources: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources", isDirectory: true)
    }

    static func swiftFiles() throws -> [URL] {
        let walker = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var files: [URL] = []
        while let url = walker.nextObject() as? URL { if url.pathExtension == "swift" { files.append(url) } }
        return files
    }

    @Test func userFacingStringsFollowTheCopyRules() throws {
        let files = try Self.swiftFiles()
        let markers = ["/Settings/", "/Overlay/", "AppDelegate"]
        let ui = files.filter { file in markers.contains { file.path.contains($0) } }
        let violations = CopyRules.check(sources: files, uiFiles: ui)
        #expect(violations.isEmpty, "\(violations.map(\.description).joined(separator: "\n"))")
    }

    /// The name lives in Brand.swift only, so renaming the app is one edit.
    @Test func theNameAppearsOnlyInBrand() throws {
        let brand = Self.sources.appendingPathComponent("AnnouncerCore/Brand.swift")
        let text = try String(contentsOf: brand, encoding: .utf8)
        let name = try #require(text.firstMatch(of: /static let name = "([^"]+)"/)?.output.1)
        for file in try Self.swiftFiles() where file.lastPathComponent != "Brand.swift" {
            let body = try String(contentsOf: file, encoding: .utf8)
            #expect(!body.contains(String(name)), "\(file.lastPathComponent) mentions \(name); use Brand.name")
        }
    }
}
