#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func findAnyOfMatchesKotlinSearchBoundariesWithBundledRuntime() throws {
        let source = #"""
        fun main() {
            val text = "abc"
            val builder = StringBuilder("abc")
            val multiple = listOf("", "z")
            val single = listOf("")
            println(text.indexOfAny(multiple, startIndex = 4))
            println(text.findAnyOf(multiple, startIndex = 4))
            println(builder.indexOfAny(multiple, startIndex = 4))
            println(builder.findAnyOf(multiple, startIndex = 4))
            println(text.lastIndexOfAny(multiple, startIndex = 3))
            println(text.findLastAnyOf(multiple, startIndex = 3))
            println(builder.lastIndexOfAny(multiple, startIndex = 3))
            println(builder.findLastAnyOf(multiple, startIndex = 3))
            println(text.indexOfAny(single, startIndex = 4))
            println(text.findAnyOf(single, startIndex = 4))
            println(builder.indexOfAny(single, startIndex = 4))
            println(builder.findAnyOf(single, startIndex = 4))
            println(text.lastIndexOfAny(single, startIndex = 3))
            println(text.findLastAnyOf(single, startIndex = 3))
            println(builder.lastIndexOfAny(single, startIndex = 3))
            println(builder.findLastAnyOf(single, startIndex = 3))

            val supplementary = listOf("𐐨")
            val capital = "𐐀"
            val capitalBuilder = StringBuilder(capital)
            println(capital.indexOfAny(supplementary, ignoreCase = true))
            println(capital.lastIndexOfAny(supplementary, ignoreCase = true))
            println(capital.findAnyOf(supplementary, ignoreCase = true))
            println(capital.findLastAnyOf(supplementary, ignoreCase = true))
            println(capitalBuilder.indexOfAny(supplementary, ignoreCase = true))
            println(capitalBuilder.lastIndexOfAny(supplementary, ignoreCase = true))
            println(capitalBuilder.findAnyOf(supplementary, ignoreCase = true))
            println(capitalBuilder.findLastAnyOf(supplementary, ignoreCase = true))
        }
        """#
        try assertJVMOutput(source, expected: "-1\nnull\n-1\nnull\n2\n(2, )\n2\n(2, )\n3\n(3, )\n-1\nnull\n3\n(3, )\n2\n(2, )\n0\n0\n(0, 𐐨)\n(0, 𐐨)\n-1\n-1\nnull\nnull\n", mode: .jvmJar, includeJVMRuntime: true)
    }
}
#endif
