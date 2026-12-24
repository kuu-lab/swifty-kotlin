#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ImplicitExtensionNestedCallTests {
    enum Scenario: CaseIterable {
        case extensionFallback, memberPriority, noExtension, genuineArgumentError

        var source: String {
            let argumentType = self == .memberPriority ? "String" : "Int"
            let extensionDeclaration = self == .noExtension ? "" :
                "fun <T> Receiver.choose(prefix: T, value: String): T = prefix"
            let argument = self == .genuineArgumentError ? "missing" : ""
            let parameters = self == .genuineArgumentError ? "seed: Int" : ""
            return """
            class Receiver { fun choose(prefix: String, value: \(argumentType)): String = prefix }
            \(extensionDeclaration)
            fun <T : String> payload(\(parameters)): T = "nested" as T
            fun Receiver.probe(): String = choose(value = payload(\(argument)), prefix = "prefix")
            """
        }
    }

    @Test(arguments: Scenario.allCases)
    func implicitExtensionUsesItsOwnNestedArgumentContext(scenario: Scenario) throws {
        let context = makeContextFromSource(scenario.source, includeStdlib: false)
        try runSema(context)
        try check(context, scenario: scenario)
    }

    private func check(_ context: CompilationContext, scenario: Scenario) throws {
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let outer = try #require(nameRefCallExprID(named: "choose", in: ast, interner: context.interner))
        let nested = try #require(nameRefCallExprID(named: "payload", in: ast, interner: context.interner))
        let nestedRange = try #require(ast.arena.exprRange(nested))
        switch scenario {
        case .noExtension, .genuineArgumentError:
            let expectedCode = scenario == .noExtension ? "KSWIFTK-SEMA-INFER" : "KSWIFTK-SEMA-0022"
            #expect(context.errorDiagnostics.contains { diagnostic in
                diagnostic.code == expectedCode
                    && diagnostic.primaryRange.map { nestedRange.contains($0) } == true
            }, "A genuine nested failure must not be cleared: \(context.errorDiagnostics)")
        case .extensionFallback, .memberPriority:
            #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.errorDiagnostics)")
            let binding = try #require(sema.bindings.callBinding(for: outer))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            let expectedPath = scenario == .memberPriority ? ["Receiver", "choose"] : ["choose"]
            #expect(chosen.fqName.map(context.interner.resolve) == expectedPath)
            #expect(binding.parameterMapping == [0: 1, 1: 0])
            #expect(sema.bindings.exprType(for: outer) == sema.types.stringType)
            #expect(sema.bindings.exprType(for: nested) == sema.types.stringType)
            #expect(sema.bindings.callBinding(for: nested)?.substitutedTypeArguments == [sema.types.stringType])
        }
    }
}
#endif
