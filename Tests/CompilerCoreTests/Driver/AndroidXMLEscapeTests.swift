@testable import CompilerCore
import Foundation
import Testing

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
}
