#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InferredFunctionReturnLeanTests {
    @Test
    func leanDecisionsDecodeEveryAction() {
        #expect(LeanParser.inferredFunctionReturnStart(isRegistered: true, isChecked: false, isChecking: false, isDeferred: true) == .eager)
        #expect(LeanParser.inferredFunctionReturnStart(isRegistered: true, isChecked: true, isChecking: false, isDeferred: false) == .skip)
        #expect(LeanParser.inferredFunctionReturnProbe(hasError: true, hasRecursiveError: false) == .rollback)
        #expect(LeanParser.inferredFunctionReturnProbe(hasError: true, hasRecursiveError: true) == .keep)
        #expect(LeanParser.inferredFunctionReturnRecursion(isRegistered: true, isChecking: false, hasDuplicateDiagnostic: false) == .inactive)
        #expect(LeanParser.inferredFunctionReturnRecursion(isRegistered: true, isChecking: true, hasDuplicateDiagnostic: true) == .deferOnly)
        #expect(LeanParser.inferredFunctionReturnRecursion(isRegistered: true, isChecking: true, hasDuplicateDiagnostic: false) == .deferAndDiagnose)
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
