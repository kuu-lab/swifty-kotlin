#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct RangeMemberFallbackEligibilityTests {
    @Test func resolvesRangeAndProgressionCalls() throws {
        _ = try semaContext(from: """
        fun intRange(r: IntRange): List<List<Int>> = r.windowed(size = 2, partialWindows = true)
        fun intProgression(p: IntProgression): Int? = p.firstOrNull { it > 1 }
        fun longRange(r: LongRange, n: Int): Boolean = r.contains(n)
        fun longProgression(p: LongProgression): Long? = p.firstOrNull()
        fun charRange(r: CharRange): List<Char> = r.map { c -> c }
        fun charProgression(): Char? = ('c' downTo 'a').firstOrNull()
        fun uintRange(r: UIntRange): List<List<UInt>> = r.windowed(2)
        fun uintProgression(p: UIntProgression): List<List<UInt>> = p.windowed(2, 1, true)
        fun ulongRange(r: ULongRange, n: UInt): Boolean = r.contains(n)
        fun ulongProgression(p: ULongProgression): List<List<ULong>> = p.windowed(2, 1)
        """, includeStdlib: true)
    }

    @Test func sameNameUserExtensionStillResolves() throws {
        let ctx = try semaContext(from: """
        fun LongRange.map(marker: String): String = marker
        fun use(r: LongRange): String = r.map(marker = "user")
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let userMap = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("map")]))
        let userBindings = ast.arena.exprs.indices.filter {
            sema.bindings.callBinding(for: ExprID(rawValue: Int32($0)))?.chosenCallee == userMap
        }
        #expect(userBindings.count == 1)
    }
}
#endif
