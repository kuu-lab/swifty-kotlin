#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension DeclarationGraphBuilderTests {
    @Test
    func identifierScanUsesByteClassification() {
        let data = Data("23foo007 Foo_9 _7 aé2 🙂4 ×9 foo007".utf8)
        #expect(DeclarationGraphBuilder.identifiers(in: data) == ["foo007", "Foo_9", "_7", "aé2", "🙂4", "×9"])
    }

    @Test
    func identifierScanRetainsEmptyAndQuotedBodies() {
        let data = Data("`` `two words` `9-x\ry` `inner-NAME`tail".utf8)
        #expect(DeclarationGraphBuilder.identifiers(in: data) == ["", "two words", "9-x\ry", "inner-NAME", "tail"])
    }

    @Test
    func identifierScanResumesAfterUnclosedBacktick() {
        let data = Data("`one two\n`closed phrase` `three\r\nfour `five-six".utf8)
        #expect(DeclarationGraphBuilder.identifiers(in: data) == ["one", "two", "closed phrase", "three", "four", "five", "six"])
    }

    @Test
    func identifierScanRepairsUTF8WithinEachSpan() {
        let data = Data([0xFF, 0x31, 0x20, 0xE2, 0x82, 0x20, 0x60, 0x61, 0x80, 0x00, 0x60, 0x20, 0xA1])
        #expect(DeclarationGraphBuilder.identifiers(in: data) == ["�1", "�", "a�\0"])
    }

    @Test
    func identifierScanHonorsNonzeroSliceBounds() {
        let bytes = Data("outsidepre `left right` tailoutside".utf8)
        let slice = bytes[7 ..< (bytes.count - 7)]
        #expect(slice.startIndex == 7)
        #expect(DeclarationGraphBuilder.identifiers(in: slice) == ["pre", "left right", "tail"])
        #expect(DeclarationGraphBuilder.identifiers(in: bytes[7 ..< 7]).isEmpty)
        #expect(DeclarationGraphBuilder.identifiers(in: Data("123 = \r\n".utf8)).isEmpty)
    }
}
#endif
