import Testing
@testable import CompilerCore

@Suite("Metro qualifier key Lean migration")
struct MetroQualifierKeyLeanMigrationTests {
    private func be32(_ value: UInt32) -> [UInt8] {
        [UInt8(truncatingIfNeeded: value >> 24), UInt8(truncatingIfNeeded: value >> 16), UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)]
    }

    private func stringBytes(_ text: String) -> [UInt8] {
        let utf8 = Array(text.utf8)
        return be32(UInt32(utf8.count)) + utf8
    }

    private func annotation(_ descriptor: String, count: UInt32, _ elements: [UInt8]) -> [UInt8] {
        stringBytes(descriptor) + be32(count) + elements
    }

    private func element(_ name: String, _ value: [UInt8]) -> [UInt8] {
        stringBytes(name) + value
    }

    private func intValue(_ bits: UInt32) -> [UInt8] { [1] + be32(bits) }
    private func stringValue(_ text: String) -> [UInt8] { [0] + stringBytes(text) }
    private func floatValue(_ bits: UInt32) -> [UInt8] { [3] + be32(bits) }
    private func arrayValue(_ values: [[UInt8]]) -> [UInt8] {
        [10] + be32(UInt32(values.count)) + values.flatMap { $0 }
    }

    private func canonical(_ bytes: [UInt8]) -> String? {
        LeanParser.metroQualifierKey(bytes).map { String(decoding: $0, as: UTF8.self) }
    }

    @Test("Explicit values override defaults and names are sorted")
    func explicitOverrideAndNameOrder() throws {
        let input = annotation("LQ", count: 3,
            element("z", intValue(1)) +
            element("a", intValue(2)) +
            element("z", intValue(3))
        )
        #expect(try #require(canonical(input)) == "LQa=I2,z=I3")
    }

    @Test("Arrays, UTF-8 lengths, float bits, signed ints, and nested annotations are preserved")
    func typedValueEncoding() throws {
        let nested = annotation("LN", count: 2,
            element("z", intValue(1)) + element("a", intValue(2))
        )
        let input = annotation("LQ", count: 5,
            element("arr", arrayValue([intValue(1), intValue(2)])) +
            element("f", floatValue(0x3F800000)) +
            element("i", intValue(0xFFFFFFFF)) +
            element("nested", [11] + nested) +
            element("str", stringValue("é"))
        )
        #expect(try #require(canonical(input)) == "LQarr=[I1,I2],f=F1065353216,i=I-1,nested=LNa=I2,z=I1,str=s2:é")
    }

    @Test("Array order changes the canonical key")
    func arrayOrderIsSignificant() throws {
        let forward = annotation("LQ", count: 1, element("a", arrayValue([intValue(1), intValue(2)])))
        let reverse = annotation("LQ", count: 1, element("a", arrayValue([intValue(2), intValue(1)])))
        #expect(try #require(canonical(forward)) == "LQa=[I1,I2]")
        #expect(try #require(canonical(reverse)) == "LQa=[I2,I1]")
    }

    @Test("Malformed input is rejected so production can use the compatibility path")
    func malformedInputRejected() {
        #expect(canonical([0, 0, 0, 4, 76]) == nil)
    }
}
