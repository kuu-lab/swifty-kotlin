#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing

extension JVMBackendTests {
    private func comparatorSelectorContext(source: String, root: URL) throws -> CompilationContext {
        let input = root.appendingPathComponent("Selector.kt")
        try source.write(to: input, atomically: true, encoding: .utf8)
        let ctx = CompilationContext(
            options: CompilerOptions(moduleName: "Selector", inputs: [input.path],
                outputPath: root.appendingPathComponent("classes").path,
                emit: .jvmClass, target: .hostDefault()),
            sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        #expect(!ctx.options.includeStdlib)
        for phase: CompilerPhase in [
            LoadSourcesPhase(), JVMPreparationPhase(), LexPhase(), ParsePhase(),
            BuildASTPhase(), SemaPhase(),
        ] {
            try phase.run(ctx)
        }
        return ctx
    }

    @Test
    func jvmComparatorSingleSelectorKeepsDeclaredReceiverType() throws {
        try withWorkspace { root in
            let ctx = try comparatorSelectorContext(source: """
                import kotlin.comparisons.compareBy
                import kotlin.comparisons.compareByDescending
                import kotlin.comparisons.compareBy as ordinaryCompareBy
                import kotlin.comparisons.compareByDescending as ordinaryDescending
                fun typed(c: Comparator<String>): Comparator<String> = c.thenBy { it }
                fun direct(): Comparator<String> = compareBy<String> { it.length }
                fun inferred(): Comparator<String> = compareBy { it.length }
                fun named(): Comparator<String> = compareBy<String>(selector = { it.length })
                fun stored(s: (String) -> Comparable<*>?): Comparator<String> = compareBy(s)
                fun descending(): Comparator<String> = compareByDescending<String> { it.length }.thenBy { it }
                fun aliasChain(): Comparator<String> = ordinaryCompareBy<String> { it.length }.thenBy { it }
                fun aliasDescending(): Comparator<String> = ordinaryDescending<String> { it.length }.thenBy { it }
                fun chain(): Comparator<String> = compareBy<String> { it.length }.thenBy { it }
                """, root: root)
            #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let owner = try #require(sema.symbols.lookupNominal(fqName: ["java", "util", "Comparator"].map(ctx.interner.intern)))
            var factories = 0
            var compositions = 0
            for index in ast.arena.exprs.indices {
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id),
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { continue }
                let name: String
                switch ast.arena.expr(id) {
                case let .call(callee, _, _, _):
                    guard case let .nameRef(calleeName, _) = ast.arena.expr(callee) else { continue }
                    name = ctx.interner.resolve(calleeName)
                    guard ["compareBy", "compareByDescending", "ordinaryCompareBy", "ordinaryDescending"].contains(name) else { continue }
                    factories += 1
                case let .memberCall(receiver, calleeName, _, _, _):
                    name = ctx.interner.resolve(calleeName)
                    guard name == "thenBy" else { continue }
                    compositions += 1
                    let receiverType = try #require(sema.bindings.exprType(for: receiver))
                    guard case let .classType(nominal) = sema.types.kind(of: receiverType) else {
                        Issue.record("Expected the declared Comparator receiver")
                        continue
                    }
                    #expect(nominal.classSymbol == owner)
                    #expect(nominal.args == [.invariant(sema.types.stringType)])
                default:
                    continue
                }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(declaration.fqName.dropLast().map(ctx.interner.resolve) == ["kotlin", "comparisons"])
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
                #expect(binding.parameterMapping == [0: 0])
                #expect(binding.substitutedTypeArguments == [sema.types.stringType])
                let result = try #require(sema.bindings.exprType(for: id))
                guard case let .classType(nominal) = sema.types.kind(of: result) else {
                    Issue.record("Expected declared JVM Comparator result")
                    continue
                }
                #expect(nominal.classSymbol == owner)
                #expect(nominal.args == [.invariant(sema.types.stringType)])
            }
            #expect(factories == 8)
            #expect(compositions == 5)
        }
    }

    @Test
    func jvmComparatorSingleSelectorPreservesLocalShadowing() throws {
        try withWorkspace { root in
            let ctx = try comparatorSelectorContext(source: """
                fun localFunction(): String {
                    fun <T> compareBy(selector: (T) -> Int): String = "local"
                    return compareBy<String> { it.length }
                }
                fun localValue(): String {
                    val compareBy: ((String) -> Int) -> String = { "local" }
                    return compareBy { it.length }
                }
                """, root: root)
            #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
        }
    }

    @Test(arguments: [
        "fun bad() = compareBy<String, Int> { it.length }",
        "fun bad() = compareBy<String>(bogus = { x: String -> x.length })",
        "fun bad() = compareBy<String> { x: Int -> x }",
        "fun bad() = compareByDescending<String>(bogus = { x: String -> x.length })",
    ])
    func jvmComparatorSingleSelectorRejectsInvalidCalls(source: String) throws {
        try withWorkspace { root in
            let ctx = try comparatorSelectorContext(source: source, root: root)
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(!errors.isEmpty)
            #expect(errors.allSatisfy { $0.primaryRange != nil })
        }
    }
}
#endif
