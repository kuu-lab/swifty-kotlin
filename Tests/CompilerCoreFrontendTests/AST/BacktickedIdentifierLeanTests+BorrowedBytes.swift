@testable import CompilerCore
import Foundation
import Testing

extension BacktickedIdentifierLeanTests {
    @Test
    func borrowedScansUseOffsetsRelativeToTheSlice() throws {
        let storage = Data([0x60, 0x61, 0x60, 0xFF, 0x0D, 0x0A, 0xCE, 0xB1, 0x60, 0x60])
        let slice = storage[1 ..< 9]
        let closed = try #require(LeanParser.scanBacktickedIdentifier(slice, 2))
        #expect(closed.end == 8)
        #expect(!closed.needsDiagnostic)

        let unclosed = try #require(LeanParser.scanBacktickedIdentifier(slice.dropLast(), 2))
        #expect(unclosed.end == 7)
        #expect(unclosed.needsDiagnostic)

        let terminal = try #require(LeanParser.scanBacktickedIdentifier(slice, slice.count))
        #expect(terminal.end == slice.count)
        #expect(terminal.needsDiagnostic)
        for invalid in [-1, 0, slice.count + 1, Int.max] {
            #expect(LeanParser.scanBacktickedIdentifier(slice, invalid) == nil)
        }
    }
}
