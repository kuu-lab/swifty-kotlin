#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension SourcePositionConversionTests {
    @Test
    func borrowedWindowsPreserveByteBoundariesAndSignedCoordinates() {
        let bytes = Data("α\r\n😀\n".utf8)
        let starts = LeanParser.sourceLineStarts(bytes)
        #expect(starts == [0, 4, 9])

        func check(_ coordinate: Int, character: Int? = nil, line: Int, bytes expected: Range<Int>) {
            let window = LeanParser.sourceWindow(
                lineStarts: starts, fileSize: bytes.count, coordinate: coordinate, utf16Character: character
            )
            #expect(window.line == line)
            #expect(window.bytes == expected)
        }

        check(Int.min, line: 0, bytes: 0 ..< 0)
        check(3, line: 0, bytes: 0 ..< 3)
        check(4, line: 1, bytes: 4 ..< 4)
        check(7, line: 1, bytes: 4 ..< 7)
        check(Int.max, line: 2, bytes: 9 ..< 9)
        check(-1, character: Int.max, line: 0, bytes: 0 ..< 0)
        check(1, character: Int.min, line: 1, bytes: 4 ..< 4)
        check(1, character: 0, line: 1, bytes: 4 ..< 4)
        check(1, character: 1, line: 1, bytes: 4 ..< 9)
        check(2, character: 2, line: 2, bytes: 9 ..< 9)
        check(Int.max, character: 1, line: Int.max, bytes: 9 ..< 9)

        let empty = LeanParser.sourceWindow(lineStarts: [], fileSize: 0, coordinate: 17)
        #expect(empty.line == 0)
        #expect(empty.bytes.isEmpty)
    }
}
#endif
