#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite("Driver.AndroidXMLEntityLeanMigration")
struct AndroidXMLEntityLeanMigrationTests {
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
}
#endif
