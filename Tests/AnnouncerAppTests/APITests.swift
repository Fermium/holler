@testable import Announcer
import AnnouncerCore
import FermiumAPI
import Foundation
import Testing

@Suite struct APITests {
    @Test func descriptionIsConsistent() {
        #expect(APIContract.assertDocumented(routes: APISpec.endpoints.map { ($0.verb.rawValue, $0.path) }, description: APISpec.description) == [])
    }

    @Test func everyMCPToolHasAnHTTPRoute() {
        let routed = Set(APISpec.endpoints.compactMap(\.mcpTool))
        let tools = Set(MCPTools.tools.map(\.name))
        #expect(routed == tools)
    }

    @Test func documentIsOpenAPI31() {
        let doc = APISpec.description.openAPIDocument(port: Brand.defaultPort)
        #expect(doc["openapi"]?.stringValue == "3.1.0")
        for e in APISpec.endpoints {
            let declared = e.parameters.filter { $0.location == .path }.map(\.name)
            let inPath = e.path.split(separator: "/").filter { $0.hasPrefix("{") }.map { String($0.dropFirst().dropLast()) }
            #expect(declared == inPath, "\(e.operationID)")
        }
    }

    @Test func announceSchemaMatchesTheParser() {
        guard case .object(let fields, _) = APISpec.components.first(where: { $0.0 == "Announce" })?.1 else {
            Issue.record("no Announce component")
            return
        }
        #expect(Set(fields.map(\.name)) == AnnouncementParser.fields)
        let tool = MCPTools.tools.first { $0.name == "announce" }
        let properties = tool?.inputSchemaJSON?["properties"]
        for name in AnnouncementParser.fields { #expect(properties?[name] != nil, "announce tool lacks \(name)") }
    }
}
