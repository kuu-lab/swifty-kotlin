#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ContentAddressedKeyLeanParityTests {
    @Test
    func countsUTF8BytesAndPreservesEmptyPartsAndOrder() {
        let material = LeanParser.contentAddressedKeyMaterial(["", "é", "2:", "", "😀"])
        #expect(material == Data("0:2:é2:2:0:4:😀".utf8))
    }
}
#endif
