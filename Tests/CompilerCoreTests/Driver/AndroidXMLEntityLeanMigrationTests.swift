#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite("Driver.AndroidXMLEntityLeanMigration")
struct AndroidXMLEntityLeanMigrationTests {
    private enum ReferenceOutcome: Equatable {
        case success(scalar: UInt32, next: Int)
        case missingSemicolon(next: Int)
        case unknownEntity(next: Int)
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

    /// Copy of the pre-migration scalar scan, including the twelve-Character
    /// body cap and Swift's `UInt32` string conversion edge cases.
    private func referenceDecode(_ scalars: [Unicode.Scalar], start: Int) -> ReferenceOutcome {
        var index = start
        guard index < scalars.count, scalars[index] == "&" else {
            return .missingSemicolon(next: index)
        }
        index += 1
        var body = ""
        while index < scalars.count, scalars[index] != ";", body.count < 12 {
            body.unicodeScalars.append(scalars[index])
            index += 1
        }
        guard index < scalars.count, scalars[index] == ";" else {
            return .missingSemicolon(next: index)
        }
        index += 1
        let scalar: UInt32?
        switch body {
        case "amp": scalar = 0x26
        case "lt": scalar = 0x3C
        case "gt": scalar = 0x3E
        case "quot": scalar = 0x22
        case "apos": scalar = 0x27
        default:
            let value = body.hasPrefix("#x") ? UInt32(body.dropFirst(2), radix: 16)
                : body.hasPrefix("#") ? UInt32(body.dropFirst()) : nil
            scalar = value.flatMap { Unicode.Scalar($0) }?.value
        }
        guard let scalar else { return .unknownEntity(next: index) }
        return .success(scalar: scalar, next: index)
    }

    private func leanOutcome(_ scalars: [Unicode.Scalar], start: Int) throws -> ReferenceOutcome {
        let values = scalars.map(\.value)
        switch try #require(LeanParser.decodeXMLEntity(values, start: start)) {
        case let .success(scalar, next):
            return .success(scalar: scalar, next: next)
        case let .missingSemicolon(next):
            return .missingSemicolon(next: next)
        case let .unknownEntity(next):
            return .unknownEntity(next: next)
        case .notEntity:
            return .missingSemicolon(next: 0)
        }
    }

    @Test
    func entityDecisionsMatchTheLegacyScalarScan() throws {
        let inputs = [
            "&amp;", "&lt;", "&gt;", "&quot;", "&apos;", "&AMP;",
            "&#65;", "&#+65;", "&#0041;", "&#x41;", "&#x4A;", "&#x4a;", "&#x+41;",
            "&#128512;", "&#x1F600;", "&#x10FFFF;", "&#0;",
            "&#55296;", "&#57343;", "&#xD800;", "&#xDFFF;", "&#x110000;",
            "&#4294967295;", "&#4294967296;", "&#xFFFFFFFF;", "&#x100000000;",
            "&#;", "&#x;", "&#+;", "&#x+;", "&#X41;", "&#xG;", "&#12x;",
            "&nope;", "&amp", "&abcdefghijkl;", "&abcdefghijklm;", "&abcdefghijklm",
        ]
        for text in inputs {
            let scalars = Array(text.unicodeScalars)
            #expect(try leanOutcome(scalars, start: 0) == referenceDecode(scalars, start: 0))
        }
        let prefixed = Array("xx&amp;".unicodeScalars)
        #expect(try leanOutcome(prefixed, start: 2) == referenceDecode(prefixed, start: 2))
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
