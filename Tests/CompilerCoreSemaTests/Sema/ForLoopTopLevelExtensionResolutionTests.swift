@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ForLoopTopLevelExtensionResolutionTests {
    @Test
    func acceptsTopLevelExtensionIteratorOperator() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
            class Values(val value: String)
            operator fun Values.iterator(): Iterator<String> = object : Iterator<String> {
                var count = 0
                override fun hasNext(): Boolean = count < 2
                override fun next(): String { count++; return value }
            }
            fun test(values: Values) {
                for (value in values) { println(value) }
            }
            """, allowDefaultStdlibLibrary: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
