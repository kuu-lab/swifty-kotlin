#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite("Driver.AndroidXMLSerializationLeanMigration")
struct AndroidXMLSerializationLeanMigrationTests {
    @Test
    func serializationMatchesGoldenForEscapingAttributesAndNestedIndentation() {
        let root = AndroidXMLElement(name: "manifest", attributes: [
            ("z", "&amp;"),
            ("a", "<![CDATA[x]]>\"é🙂"),
        ])
        root.text = "  <![CDATA[y]]> & é🙂\n"
        let child = AndroidXMLElement(name: "uses-feature", attributes: [("android:name", "café")])
        child.text = "  child <text>  "
        let empty = AndroidXMLElement(name: "empty")
        child.children.append(empty)
        root.children.append(child)

        #expect(root.serialized() ==
            "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n" +
            "<manifest z=\"&amp;amp;\" a=\"&lt;![CDATA[x]]&gt;&quot;é🙂\">&lt;![CDATA[y]]&gt; &amp; é🙂\n" +
            "    <uses-feature android:name=\"café\">child &lt;text&gt;\n" +
            "        <empty />\n" +
            "    </uses-feature>\n" +
            "</manifest>\n")
    }

    @Test
    func unicodeWhitespaceIsTrimmedLikeTheSwiftWriter() {
        let element = AndroidXMLElement(name: "space")
        element.text = "\u{a0}\u{2007}\u{200b}\u{2028}x\u{3000}\u{a0}\u{200b}"
        #expect(element.serialized().contains("<space>x</space>"))
    }

    @Test
    func roundtripPreservesSpecialTextAttributesAndNestedStructure() throws {
        let root = AndroidXMLElement(name: "manifest", attributes: [("xmlns:android", "&\""), ("package", "é🙂")])
        root.text = "  alpha & beta  "
        let child = AndroidXMLElement(name: "application", attributes: [("android:name", "<Main>")])
        child.text = "omega"
        root.children.append(child)

        let reparsed = try AndroidXMLElement.parse(Data(root.serialized().utf8))
        #expect(reparsed.attributes.map { "\($0.0)=\($0.1)" } == root.attributes.map { "\($0.0)=\($0.1)" })
        #expect(reparsed.text.trimmingCharacters(in: .whitespacesAndNewlines) == "alpha & beta")
        #expect(reparsed.child("application")?.attributes.map { "\($0.0)=\($0.1)" } == child.attributes.map { "\($0.0)=\($0.1)" })
        #expect(reparsed.child("application")?.text.trimmingCharacters(in: .whitespacesAndNewlines) == "omega")
    }
}
#endif
