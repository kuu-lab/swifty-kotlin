@testable import CompilerCore
import Foundation
import Testing

@Suite("Driver.AndroidXMLAttributeOrder")
struct AndroidXMLAttributeOrderTests {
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
}

@Suite("Driver.AndroidXMLEscape")
struct AndroidXMLEscapeTests {
    @Test
    func serializationEscapesDelimitersBeforeCombiningMarks() throws {
        let mark = "\u{301}"
        let value = "日本語 &\(mark)<\(mark)>\(mark)\"\(mark) ' e\(mark) 😀"
        let escaped = "日本語 &amp;\(mark)&lt;\(mark)&gt;\(mark)&quot;\(mark) ' e\(mark) 😀"
        let root = AndroidXMLElement(name: "manifest", attributes: [("label", value)])
        root.text = value

        let serialized = root.serialized()
        let expected = """
        <?xml version="1.0" encoding="utf-8"?>
        <manifest label="\(escaped)">\(escaped)</manifest>

        """
        #expect(serialized.utf8.elementsEqual(expected.utf8))

        let parsed = try AndroidXMLElement.parse(Data(serialized.utf8))
        let label = try #require(parsed[attribute: "label"])
        #expect(label.utf8.elementsEqual(value.utf8))
        #expect(parsed.text.utf8.elementsEqual(value.utf8))
    }

    @Test
    func serializationPreservesEmptyAndOrdinaryValues() throws {
        let value = "a&<>\"]]> &amp; '"
        let escaped = "a&amp;&lt;&gt;&quot;]]&gt; &amp;amp; '"
        let root = AndroidXMLElement(name: "root", attributes: [("empty", ""), ("value", value)])
        root.text = value

        let serialized = root.serialized()
        #expect(serialized.contains("<root empty=\"\" value=\"\(escaped)\">\(escaped)</root>"))

        let parsed = try AndroidXMLElement.parse(Data(serialized.utf8))
        #expect(parsed[attribute: "empty"] == "")
        #expect(parsed[attribute: "value"] == value)
        #expect(parsed.text == value)
    }

    private func parse(_ text: String) throws -> AndroidXMLElement {
        try AndroidXMLElement.parse(Data(text.utf8))
    }

    private func errorDescription(_ text: String) -> String? {
        do {
            _ = try parse(text)
            return nil
        } catch let error as AndroidPackagingError {
            return String(describing: error)
        } catch {
            return nil
        }
    }

    @Test
    func xmlReaderUsesDecodedEntitiesInTextAndAttributes() throws {
        let root = try parse(#"<a x="&quot;&apos;&amp;&lt;&gt;">&#128512;&#x1F600;</a>"#)
        #expect(root[attribute: "x"] == "\"'&<>")
        #expect(root.text == "😀😀")
    }

    @Test
    func xmlReaderRejectsInvalidScalarReferences() {
        for entity in ["&#55296;", "&#xD800;", "&#xDFFF;", "&#x110000;", "&#4294967296;"] {
            #expect(errorDescription("<a>\(entity)</a>")?.contains("unknown entity") == true)
        }
    }

    @Test
    func xmlReaderDistinguishesUnknownNamesAndMissingSemicolons() {
        #expect(errorDescription("<a>&nope;</a>")?.contains("unknown entity &nope;") == true)
        #expect(errorDescription("<a>&amp</a>")?.contains("expected ';'") == true)
        #expect(errorDescription("<a>&abcdefghijkl;</a>")?.contains("unknown entity") == true)
        #expect(errorDescription("<a>&abcdefghijklm;</a>")?.contains("expected ';'") == true)
    }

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
