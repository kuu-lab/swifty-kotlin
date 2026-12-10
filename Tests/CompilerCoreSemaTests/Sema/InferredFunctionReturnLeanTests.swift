#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InferredFunctionReturnLeanTests {
    @Test
    func leanStartDecisionMatchesRegistrationAndCheckingState() {
        for isRegistered in [false, true] {
            for isChecked in [false, true] {
                for isChecking in [false, true] {
                    for isDeferred in [false, true] {
                        let expected: LeanParser.InferredFunctionReturnStartAction =
                            isRegistered && !isChecked && !isChecking ? .eager : .skip
                        #expect(
                            LeanParser.inferredFunctionReturnStart(
                                isRegistered: isRegistered,
                                isChecked: isChecked,
                                isChecking: isChecking,
                                isDeferred: isDeferred
                            ) == expected,
                            "registered=\(isRegistered) checked=\(isChecked) checking=\(isChecking) deferred=\(isDeferred)"
                        )
                    }
                }
            }
        }
    }

    @Test
    func leanProbeDecisionMatchesRollbackContract() {
        for hasError in [false, true] {
            for hasRecursiveError in [false, true] {
                let expected: LeanParser.InferredFunctionReturnProbeAction =
                    hasError && !hasRecursiveError ? .rollback : .keep
                #expect(
                    LeanParser.inferredFunctionReturnProbe(
                        hasError: hasError,
                        hasRecursiveError: hasRecursiveError
                    ) == expected,
                    "error=\(hasError) recursive=\(hasRecursiveError)"
                )
            }
        }
    }

    @Test
    func leanRecursionDecisionMatchesDiagnosticAndDeferralContract() {
        for isRegistered in [false, true] {
            for isChecking in [false, true] {
                for hasDuplicateDiagnostic in [false, true] {
                    let expected: LeanParser.InferredFunctionReturnRecursionAction
                    if isRegistered && isChecking {
                        expected = hasDuplicateDiagnostic ? .deferOnly : .deferAndDiagnose
                    } else {
                        expected = .inactive
                    }
                    #expect(
                        LeanParser.inferredFunctionReturnRecursion(
                            isRegistered: isRegistered,
                            isChecking: isChecking,
                            hasDuplicateDiagnostic: hasDuplicateDiagnostic
                        ) == expected,
                        "registered=\(isRegistered) checking=\(isChecking) duplicate=\(hasDuplicateDiagnostic)"
                    )
                }
            }
        }
    }

    @Test
    func forwardDeclaredExpressionBodyInfersReturnBeforeUse() throws {
        let ctx = try semaContext(from: """
        fun consume() = read()
        fun read() = 1
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        for name in ["consume", "read"] {
            let symbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
            #expect(sema.symbols.functionSignature(for: symbol)?.returnType == sema.types.intType)
        }
    }

    @Test
    func mutuallyRecursiveInferredReturnsEmitOneRecursiveDiagnosticPerFunction() throws {
        _ = try semaContext(
            from: """
            fun first() = second()
            fun second() = first()
            """,
            expecting: [
                .error("KSWIFTK-SEMA-INFER", containing: "Recursive return type inference", count: 2),
            ],
            includeStdlib: false
        )
    }

    @Test
    func repeatedRecursiveReferencesDoNotDuplicateTheDiagnostic() throws {
        _ = try semaContext(
            from: """
            fun first() = choose(first(), first())
            fun choose(a: Any, b: Any): Any = a
            """,
            expecting: [
                .error("KSWIFTK-SEMA-INFER", containing: "Recursive return type inference", count: 1),
            ],
            includeStdlib: false
        )
    }

    @Test
    func rollbackReemitsASpeculativeProbeErrorExactlyOnce() throws {
        _ = try semaContext(
            from: """
            class Caller { fun call() = broken() }
            fun broken() = missing()
            """,
            expecting: [
                .error("KSWIFTK-SEMA-0023", containing: "Unresolved function 'missing'", count: 1),
            ],
            includeStdlib: false
        )
    }
}
#endif
