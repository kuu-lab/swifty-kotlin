@testable import CompilerCore
import Foundation
import Testing

extension AndroidManifestMergerTests {
    @Test
    func rejectsXmlBeyondTheNestingLimit() throws {
        func document(_ depth: Int) -> Data {
            Data((String(repeating: "<node>", count: depth) + String(repeating: "</node>", count: depth)).utf8)
        }
        let root = try AndroidXMLElement.parse(document(64))
        #expect(root.copy().serialized().contains("<node />"))
        #expect(throws: AndroidPackagingError.self) {
            try AndroidXMLElement.parse(document(65))
        }
    }
}
