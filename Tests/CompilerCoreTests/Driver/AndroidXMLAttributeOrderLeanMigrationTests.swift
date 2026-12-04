#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite("Driver.AndroidXMLAttributeOrderLeanMigration")
struct AndroidXMLAttributeOrderLeanMigrationTests {
    @Test
    func leanOrderingCoversRanksCaseAndEmptyKeys() throws {
        #expect(LeanParser.androidXMLAttributeBefore("xmlns:android", "package") == true)
        #expect(LeanParser.androidXMLAttributeBefore("android:name", "package") == true)
        #expect(LeanParser.androidXMLAttributeBefore("package", "z") == true)
        #expect(LeanParser.androidXMLAttributeBefore("XMLNS", "xmlns") == false)
        #expect(LeanParser.androidXMLAttributeBefore("", "a") == true)
        #expect(LeanParser.androidXMLAttributeBefore("a", "") == false)
    }

    @Test
    func serializedOutputUsesCanonicalAttributeOrder() throws {
        let element = try AndroidXMLElement.parse(Data(#"""
        <manifest z="z" android:Name="case" a="a" XMLNS="upper" package="p" android:name="n" xmlns:tools="tools" />
        """#.utf8))
        #expect(element.attributes.map(\.0) == [
            "xmlns:tools", "android:name", "package", "XMLNS", "a", "android:Name", "z",
        ])
        #expect(element.serialized().contains(
            "<manifest xmlns:tools=\"tools\" android:name=\"n\" package=\"p\" XMLNS=\"upper\" a=\"a\" android:Name=\"case\" z=\"z\" />"
        ))
    }
}
#endif
