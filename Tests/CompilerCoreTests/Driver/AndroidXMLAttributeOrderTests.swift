@testable import CompilerCore
import Foundation
import Testing

@Suite("Driver.AndroidXMLAttributeOrder")
struct AndroidXMLAttributeOrderTests {
    @Test
    func leanOrderMatchesSwiftRanksAndStableNameComparison() throws {
        let names = [
            "z", "package", "android:name", "xmlns:tools", "xmlns", "xmlnsish", "xmlns:android",
            "package2", "android:name2", "XMLNS", "xmlns\u{0345}", "xmln", "a", "ñ", "xmlnsñ",
            "Å", "\u{212B}", "aK", "a\u{212A}", "duplicate", "duplicate",
        ]
        let attributes = names.enumerated().map { ($0.element, String($0.offset)) }
        for offset in attributes.indices {
            let rotated = Array(attributes[offset...]) + attributes[..<offset]
            let expected = rotated.sorted {
                let left = referenceRank($0.0)
                let right = referenceRank($1.0)
                return left != right ? left < right : $0.0 < $1.0
            }
            let ordered = try #require(LeanParser.androidXMLAttributeOrder(rotated))
            #expect(ordered.map(\.1) == expected.map(\.1))
        }
    }

    @Test
    func parsingUsesTheAttributeOrderWhenSerializing() throws {
        let root = try AndroidXMLElement.parse(Data("""
            <manifest z="last" package="pkg" xmlns\u{0345}="ordinary" xmlns:android="ns" a="first">
              <application z="last" android:name=".App" android:name2="ordinary" />
              <empty />
              <single attr="value" />
            </manifest>
            """.utf8))
        #expect(root.serialized() == """
            <?xml version="1.0" encoding="utf-8"?>
            <manifest xmlns:android="ns" package="pkg" a="first" xmlns\u{0345}="ordinary" z="last">
                <application android:name=".App" android:name2="ordinary" z="last" />
                <empty />
                <single attr="value" />
            </manifest>

            """)
    }

    private func referenceRank(_ key: String) -> Int {
        if key.hasPrefix("xmlns") { return 0 }
        if key == "package" || key == "android:name" { return 1 }
        return 2
    }
}
