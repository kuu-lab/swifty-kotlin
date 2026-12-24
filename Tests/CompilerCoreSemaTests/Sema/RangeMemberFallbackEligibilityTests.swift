#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct RangeMemberFallbackEligibilityTests {
    @Test func integralRangeEndpointsDoNotSupplyFunctionFallbacks() throws {
        let ctx = try semaContext(from: """
        fun invalidStart() = (1..3).start()
        fun invalidInclusiveEnd() = (1L..3L).endInclusive()
        fun invalidExclusiveEnd() = (1..<3).endExclusive()
        fun invalidEndAlias() = (1u..3u).end()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 4)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.count == 4)
    }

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

    @Test func unsignedRangesAndProgressionsResolveBundledOverloads() throws {
        let receivers = [
            ("UIntRange", "UInt", "2"),
            ("UIntProgression", "UInt", "2"),
            ("ULongRange", "ULong", "2L"),
            ("ULongProgression", "ULong", "2L"),
        ]
        let source = receivers.map { receiver, element, step in
            """
            fun exercise\(receiver)(r: \(receiver)) {
                val iterator: Iterator<\(element)> = r.iterator()
                val progression: \(element)Progression = r step \(step)
                val taken: List<\(element)> = r.take(3)
                val dropped: List<\(element)> = r.drop(2)
                val chunks: List<List<\(element)>> = r.chunked(3)
                val windows: List<List<\(element)>> = r.windowed(step = 2, size = 3, partialWindows = true)
            }
            """
        }.joined(separator: "\n")
        _ = try semaContext(from: source, includeStdlib: true)
    }

    @Test func windowedArgumentsUseDeclaredParameterSlots() throws {
        let ctx = try semaContext(from: """
        fun windows(r: IntRange) {
            r.windowed(4, partialWindows = false)
            r.windowed(4, step = 2, true)
            r.windowed(step = 2, size = 4)
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let windowed = ctx.interner.intern("windowed")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr in
            guard case let .memberCall(_, name, _, args, range) = expr,
                  name == windowed,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else {
                return nil as (ExprID, [CallArgument])?
            }
            return (ExprID(rawValue: Int32(index)), args)
        }

        let expectedMappings = [[0: 0, 1: 2], [0: 0, 1: 1, 2: 2], [0: 1, 1: 0]]
        try #require(calls.count == expectedMappings.count)
        for ((id, args), mapping) in zip(calls, expectedMappings) {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.parameterTypes == [sema.types.intType, sema.types.intType, sema.types.booleanType])
            #expect(binding.parameterMapping == mapping)
            for (index, arg) in args.enumerated() {
                let slot = try #require(mapping[index])
                #expect(sema.bindings.exprType(for: arg.expr) == signature.parameterTypes[slot])
            }
        }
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
