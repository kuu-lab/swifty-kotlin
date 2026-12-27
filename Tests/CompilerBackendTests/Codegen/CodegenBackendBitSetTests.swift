#if canImport(Testing)
@testable import CompilerBackend
import Testing

@Suite
struct CodegenBackendBitSetTests {
    @Test
    func testBitSetOperationsExecuteThroughBundledKotlinSource() throws {
        let source = """
        @file:OptIn(kotlin.native.ObsoleteNativeApi::class)

        import kotlin.native.BitSet

        fun main() {
            val bits = BitSet(2)
            bits.set(1)
            bits.set(2, 4)
            bits.flip(3..4)
            bits.flip(64)
            bits.set(130)
            bits.clear(64)
            println(bits.toString())
            println(bits.size)
            println(bits.lastTrueIndex)
            println(bits.nextSetBit())
            println(bits.nextClearBit())
            println(bits.previousSetBit(200))
            println(bits.previousClearBit(3))
            println(bits.previousBit(4, true))
            println(bits[130])
            println(bits.isEmpty)

            val mask = BitSet(131)
            mask.set(4)
            mask.set(130)
            bits.and(mask)
            val extra = BitSet(200)
            extra.set(150)
            bits.or(extra)
            bits.xor(extra)
            val remove = BitSet(131)
            remove.set(130)
            bits.andNot(remove)
            println(bits.toString())
            println(bits.intersects(remove))
            val same = BitSet(200)
            same.set(4)
            println(bits.equals(same))
            println(bits.hashCode() == same.hashCode())

            var calls = 0
            val initialized = BitSet(130) { index ->
                calls += 1
                index == 0 || index == 63 || index == 64 || index == 129
            }
            println(calls)
            println(initialized.toString())
            println(initialized[65])
            initialized.set(192)
            println(initialized.size)
            println(initialized.toString())
            val empty = BitSet(0) { calls += 1; true }
            println(empty.isEmpty)
            println(calls)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "BitSetOperations",
            expected: """
            [1|2|4|130]
            131
            130
            1
            0
            130
            3
            4
            true
            false
            [4]
            false
            true
            true
            130
            [0|63|64|129]
            false
            193
            [0|63|64|129|192]
            true
            130
            """ + "\n"
        )
    }
}
#endif
