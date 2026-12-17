#if canImport(Testing)
@testable import CompilerCore
import Testing

struct KotlinMetadataD1DecodeLeanMigrationTests {
    @Test
    func packedD1FrameIgnoresPaddingAndRejectsAnIncorrectWordCount() throws {
        typealias WordInvoke = @convention(c) (
            UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int
        ) -> UInt64
        let invoke = try #require(LeanParser.featureSymbol("kswiftk_typed_invoke", as: WordInvoke.self))
        func run(_ frame: [UInt64], into output: inout [UInt64]) -> UInt64 {
            let capacity = output.count
            return frame.withUnsafeBufferPointer { input in
                output.withUnsafeMutableBufferPointer { out in
                    invoke(input.baseAddress!, input.count, out.baseAddress!, capacity)
                }
            }
        }

        // 40 meaningful bytes (4 UTF-16 units), one ignored trailing byte,
        // then seven nonzero padding bytes that are not part of the frame.
        let frame: [UInt64] = [
            KotlinMetadataD1DecodeInput.key, 41, 4, 0, 0xF1, 0xAB, 0x22, 0xFFFFFFFFFFFFFFA5,
        ]
        var output = [UInt64](repeating: 0, count: 4)
        #expect(run(frame, into: &output) == 2)
        #expect(Array(output.prefix(2)) == [3, 0x22ABF1])
        #expect(run(Array(frame.dropLast()), into: &output) == UInt64.max)
        #expect(run(frame + [0], into: &output) == UInt64.max)
        #expect(run([KotlinMetadataD1DecodeInput.key, UInt64.max], into: &output) == UInt64.max)
    }

    @Test
    func stringArrayBoundariesDoNotAffectPackedDecode() {
        let units: [UInt16] = [0xFFFF, 2, 3, 4, 5, 6, 7, 8, 9]
        let whole = String(decoding: units, as: UTF16.self)
        let first = String(decoding: Array(units.prefix(4)), as: UTF16.self)
        let second = String(decoding: Array(units.dropFirst(4)), as: UTF16.self)
        let expected: [UInt8] = [0x01, 0xC1, 0x80, 0x50, 0x30, 0x1C, 0x10]
        #expect(JVMKotlinClassMetadata.decode([whole]) == expected)
        #expect(JVMKotlinClassMetadata.decode([first, second]) == expected)
    }
}
#endif
