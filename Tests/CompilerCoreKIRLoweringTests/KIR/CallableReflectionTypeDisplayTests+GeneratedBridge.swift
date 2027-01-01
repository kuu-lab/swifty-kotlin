@testable import CompilerCore
import Testing

extension CallableReflectionTypeDisplayTests {
    @Test
    func generatedDisplayConsumesNamesInPostorderAcrossWordBoundaries() {
        let name = "名前😀"
        let nodes: [UInt64] = [
            3, 0, 0, UInt64(name.utf8.count), 0, 0, 0, 0,
            2, 1, 1, 6, 0, 0, 0, 0,
            4, 0, 2, 0, 2, 0, 0, 0,
        ]
        #expect(LeanParser.renderTypeDisplay(nodes: nodes, names: Array((name + "String").utf8))
            == "名前😀<kotlin.String?>!")
        for count in 0 ... 17 {
            let value = String(repeating: "a", count: count)
            let row: [UInt64] = [3, 0, 0, UInt64(count), 0, 0, 0, 0]
            #expect(LeanParser.renderTypeDisplay(nodes: row, names: Array(value.utf8)) == value)
        }
    }

    @Test
    func malformedDisplayRowsAreRejectedBeforeStringDecoding() throws {
        let row: [UInt64] = [3, 0, 0, 1, 0, 0, 0, 0]
        let cases: [TypeDisplayPlanInput] = [
            .init(names: [], nodes: []),
            .init(names: [65], nodes: Array(row.dropLast())),
            .init(names: [], nodes: row),
            .init(names: [65, 66], nodes: row),
            .init(names: [0xFF], nodes: row),
            .init(names: [0xC3, 0xA9], nodes: row + row),
            .init(names: [65, 66], nodes: row + row),
            .init(names: [], nodes: [8, 0, 0, 0, 1, 0, 0, 0]),
            .init(names: [], nodes: [11, 0, 0, 0, 0, 0, 0, 0]),
            .init(names: [], nodes: [1, 0, 3, 0, 0, 0, 0, 0]),
        ]
        for input in cases {
            let result = try #require(LeanParser.runScan(input))
            #expect(!result.valid)
            #expect(result.byteCount == 0)
            #expect(result.packedBytes.isEmpty)
        }
    }

    @Test
    func nestedDisplayDoesNotTruncateThePackedOutput() {
        var nodes: [UInt64] = [3, 0, 0, 1, 0, 0, 0, 0]
        for _ in 0 ..< 256 {
            nodes += [7, 1, 0, 0, 1, 0, 0, 0]
        }
        let expected = String(repeating: "kotlin.reflect.KClass<", count: 256)
            + "T" + String(repeating: ">", count: 256)
        #expect(LeanParser.renderTypeDisplay(nodes: nodes, names: [84]) == expected)
    }
}
