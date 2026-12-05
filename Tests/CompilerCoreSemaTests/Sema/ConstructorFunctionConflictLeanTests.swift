@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConstructorFunctionConflictLeanTests {
    private let code = "KSWIFTK-SEMA-0001"
    private let message = "Conflicting declarations: class constructor and top-level function with the same signature."

    @Test(arguments: [EmitMode.kirDump, .jvmJar], [false, true])
    func sourceMatchReportsTheSecondDeclaration(emit: EmitMode, factoryFirst: Bool) throws {
        let constructor = "class Factory(val value: Int)"
        let factory = "fun Factory(value: Int) = 1"
        let declarations = factoryFirst ? [factory, constructor] : [constructor, factory]
        let ctx = try compile(
            declarations.joined(separator: "\n"),
            emit: emit,
            expecting: [.error(code, containing: message)]
        )
        try expectConflictRange(ctx, declaration: declarations[1], line: 2)
    }

    @Test(arguments: [EmitMode.kirDump, .jvmJar])
    func nullableParameterMatchesOnlyAfterJVMErasure(emit: EmitMode) throws {
        let factory = "fun Factory(value: Value?) = 1"
        let ctx = try compile(
            """
            class Value
            class Factory(val value: Value)
            \(factory)
            """,
            emit: emit,
            expecting: emit.isJVM ? [.error(code, containing: message)] : []
        )
        if emit.isJVM {
            try expectConflictRange(ctx, declaration: factory, line: 3)
        }
    }

    @Test
    func receiversAndContextParametersDoNotCreateErasureConflicts() throws {
        _ = try compile(
            """
            class Scope
            class ExtensionFactory(val value: Scope)
            fun Scope.ExtensionFactory() = 1
            class ContextFactory(val value: Scope)
            @OptIn(kotlin.ExperimentalContextParameters::class)
            context(scope: Scope)
            fun ContextFactory() = 1
            """,
            emit: .jvmJar
        )
    }

    @Test
    func bindingMatchesPreviousCandidateRules() {
        for mask in 0 ..< (1 << 13) {
            func bit(_ index: Int) -> UInt8 { UInt8((mask >> index) & 1) }
            let input = ConstructorFunctionConflictInput(
                isConstructor: bit(0),
                isSynthetic: bit(1),
                hasSource: bit(2),
                isBundledStdlib: bit(3),
                isLowPriority: bit(4),
                isHidden: bit(5),
                isExpect: bit(6),
                isActual: bit(7),
                hasParent: bit(8),
                hasReceiver: bit(9),
                hasContextReceivers: bit(10),
                hasContextParameters: bit(11),
                isJVMTarget: bit(12)
            )
            let expected: LeanParser.ConstructorFunctionComparison
            if input.isSynthetic == 1 || input.hasSource == 0 || input.isBundledStdlib == 1
                || input.isLowPriority == 1 || input.isHidden == 1 {
                expected = .excluded
            } else if input.isConstructor == 1 {
                expected = .constructor
            } else if input.isExpect == 1 || input.isActual == 1 || input.hasParent == 1 || input.hasReceiver == 1
                || input.hasContextReceivers == 1 || input.hasContextParameters == 1 {
                expected = .excluded
            } else {
                expected = input.isJVMTarget == 1 ? .sourceThenJVMErased : .source
            }
            #expect(LeanParser.constructorFunctionComparison(input) == expected)
        }
    }

    private func compile(
        _ source: String,
        emit: EmitMode,
        expecting diagnostics: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        if !emit.isJVM {
            return try semaContext(from: source, expecting: diagnostics, includeStdlib: false)
        }
        let ctx = makeContextFromSource(source, emit: emit, includeStdlib: false)
        try runSema(ctx)
        assertExpectedDiagnostics(diagnostics, in: ctx)
        return ctx
    }

    private func expectConflictRange(
        _ ctx: CompilationContext,
        declaration: String,
        line: Int
    ) throws {
        let diagnostic = try #require(ctx.errorDiagnostics.first)
        let range = try #require(diagnostic.primaryRange)
        #expect(diagnostic.message == message)
        #expect(ctx.sourceManager.lineColumn(of: range.start) == LineColumn(line: line, column: 1))
        #expect(ctx.sourceManager.slice(range) == declaration)
    }
}
