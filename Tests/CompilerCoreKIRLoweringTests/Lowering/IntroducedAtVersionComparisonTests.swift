#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct IntroducedAtVersionComparisonTests {
    @Test
    func equivalentSpellingsNumericLengthsAndQualifierRanksDriveWrapperSets() throws {
        let source = """
        @file:OptIn(ExperimentalVersionOverloading::class)

        fun sameRank(
            value: Int = 0,
            @IntroducedAt("1rc1") first: Int = 1,
            @IntroducedAt("1cr1") second: Int = 2,
        ): Int = value + first + second

        fun numericLengths(
            value: Int = 0,
            @IntroducedAt("0000000000000000000000000000000000000002") two: Int = 2,
            @IntroducedAt("10") ten: Int = 10,
        ): Int = value + two + ten

        fun unknownQualifier(
            value: Int = 0,
            @IntroducedAt("1zz") unknown: Int = 1,
            @IntroducedAt("1") release: Int = 2,
        ): Int = value + unknown + release

        fun releaseCandidate(
            value: Int = 0,
            @IntroducedAt("1rc1") rc: Int = 1,
            @IntroducedAt("1ga") release: Int = 2,
        ): Int = value + rc + release
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "IntroducedAtVersionComparison",
                emit: .kirDump,
                includeStdlib: false
            )
            try runToLowering(ctx)
            #expect(!ctx.diagnostics.hasError)
            let module = try #require(ctx.kir)

            func syntheticParameterCounts(_ name: String) -> [Int] {
                module.arena.declarations.compactMap { declaration in
                    guard case let .function(function) = declaration,
                          function.name == ctx.interner.intern(name),
                          let sema = ctx.sema,
                          sema.symbols.symbol(function.symbol)?.flags.contains(.synthetic) == true,
                          let signature = sema.symbols.functionSignature(for: function.symbol)
                    else { return nil }
                    return signature.parameterTypes.count
                }.sorted()
            }

            #expect(syntheticParameterCounts("sameRank") == [1])
            #expect(syntheticParameterCounts("numericLengths") == [1, 2])
            #expect(syntheticParameterCounts("unknownQualifier") == [1, 2])
            #expect(syntheticParameterCounts("releaseCandidate") == [1, 2])
        }
    }
}
#endif
