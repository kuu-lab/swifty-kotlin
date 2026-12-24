@testable import CompilerCore
@testable import CompilerTestSupport
import RuntimeABI
import Testing

@Suite
struct RuntimeRangeFactoryTests {
    @Test
    func existingRangeFactoryABIAndLegacyResultConversionPolicyAreDistinct() throws {
        for factory in RuntimeRangeFactory.allCases {
            let abi = try #require(RuntimeABISpec.byName[factory.rawValue])
            #expect(abi.returnType == .intptr)
            #expect(abi.parameters.count == 2)
            #expect(!abi.isThrowing)
        }
        let legacy = Set(RuntimeRangeFactory.allCases.filter(\.suppressesLegacyResultConversion))
        #expect(legacy == Set([.intOpen, .longOpen, .charOpen, .uintOpen]))
        #expect(RuntimeRangeFactory.ulongOpen.nominalClassName == "ULongRange")
        #expect(!RuntimeRangeFactory.ulongOpen.suppressesLegacyResultConversion)
        #expect(RuntimeRangeFactory.doubleOpen.nominalClassName == nil)
        #expect(RuntimeRangeFactory(rawValue: "__kk_range_first") == nil)
    }

    @Test
    func ordinaryUntilDeclarationsKeepNominalRangeResults() throws {
        let ctx = try kirContext(from: """
        fun ints(): IntRange = 1 until 4
        fun longs(): LongRange = 1L until 4L
        fun chars(): CharRange = 'a' until 'd'
        fun uints(): UIntRange = 1u until 4u
        fun ulongs(): ULongRange = 1uL until 4uL
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        for (function, expectedClass) in [
            ("ints", "IntRange"), ("longs", "LongRange"), ("chars", "CharRange"),
            ("uints", "UIntRange"), ("ulongs", "ULongRange"),
        ] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let call = try #require(kirCalls(in: body).first { call in
                guard let symbol = call.symbol else { return false }
                return sema.symbols.symbol(symbol)?.name == ctx.interner.intern("until")
            })
            let symbol = try #require(call.symbol)
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            #expect(RuntimeRangeFactory(rawValue: ctx.interner.resolve(call.callee)) == nil)
            let result = try #require(call.result)
            let type = try #require(module.arena.exprType(result))
            guard case let .classType(nominal) = sema.types.kind(of: type) else {
                Issue.record("Expected nominal range result for \(function), got \(sema.types.kind(of: type))")
                continue
            }
            #expect(sema.symbols.symbol(nominal.classSymbol)?.fqName
                == ["kotlin", "ranges", expectedClass].map(ctx.interner.intern))
        }
    }
}
