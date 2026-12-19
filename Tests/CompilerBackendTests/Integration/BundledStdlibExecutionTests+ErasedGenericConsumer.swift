@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func erasedGenericClaimConsumers() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("unchecked_cast_claim_consumers.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: """
            ne:true
            eq-null:false
            id-eq-self:false
            id-ne-null:true
            eq-other:false
            is-claimed:true
            is-ci:true
            is-c:true
            is-i1:true
            not-is-claimed:false
            is-claimed-nullable:false
            is-c-nullable:true
            null-is-nullable:true
            as:CCE
            safe-as-claimed:true
            safe-as-c:true
            bang:CI1I2
            template:CI1I2
            thrown-re
            when:CCE
            typed:CCE
            typed-arg:true
            any-arg:true
            raw-is-ci:true
            raw-ne:true
            stmt-ok

            """,
            moduleName: "ErasedGenericClaimConsumers",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test
    func erasedGenericMemberResultClaim() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("kuu4594_erased_generic_member_result.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: """
            size:3
            index:CCE
            get:CCE
            iter:CCE
            valid-index:a
            valid-get:b
            valid-iter:ok:ab
            int-sum:6

            """,
            moduleName: "ErasedGenericMemberResultClaim",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test
    func erasedGenericDiscardedStatementResult() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource(
            "kuu_4393_concurrent_map_discarded_erased_result.kt",
            file: #filePath
        )
        try compileAndRunKotlin(
            source,
            expectedOutput: """
            9
            3
            9
            1

            """,
            moduleName: "ErasedGenericDiscardedStatementResult",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

}
