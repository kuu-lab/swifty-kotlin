#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing

extension JVMBackendTests {
    private func comparatorOrderContext(source: String, root: URL) throws -> CompilationContext {
        let file = root.appendingPathComponent("Order.kt")
        try source.write(to: file, atomically: true, encoding: .utf8)
        let ctx = CompilationContext(
            options: CompilerOptions(moduleName: "Order", inputs: [file.path],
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

    private func comparatorOrderCalls(_ ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .call(callee, _, _, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ["naturalOrder", "reverseOrder"].contains(ctx.interner.resolve(name))
            else { return nil }
            return id
        }
    }

    @Test
    func jvmComparatorOrderUsesDeclaredAliasInSema() throws {
        try withWorkspace { root in
            let ctx = try comparatorOrderContext(source: """
                import kotlin.comparisons.*
                fun <T : Comparable<T>> generic(): Comparator<T> {
                    val comparator: Comparator<T> = naturalOrder<T>()
                    return comparator
                }
                fun <T : Comparable<T>> genericReverse(): Comparator<T> {
                    val comparator: Comparator<T> = reverseOrder<T>()
                    return comparator
                }
                fun concrete(): Comparator<Int> = naturalOrder<Int>()
                fun concreteReverse(): Comparator<Int> = reverseOrder<Int>()
                fun inferred(): Comparator<Int> = naturalOrder()
                fun inferredReverse(): Comparator<Int> = reverseOrder()
                """, root: root)
            #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
            let sema = try #require(ctx.sema)
            let owner = try #require(sema.symbols.lookupNominal(fqName: ["java", "util", "Comparator"].map(ctx.interner.intern)))
            #expect(sema.symbols.symbol(owner)?.kind == .interface)
            let calls = try comparatorOrderCalls(ctx)
            #expect(calls.count == 6)
            for call in calls {
                let binding = try #require(sema.bindings.callBinding(for: call))
                let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(declaration.fqName.dropLast().map(ctx.interner.resolve) == ["kotlin", "comparisons"])
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
                #expect(binding.parameterMapping.isEmpty)
                let argument = try #require(binding.substitutedTypeArguments.first)
                #expect(binding.substitutedTypeArguments.count == 1)
                let expected = sema.types.substituteTypeParameters(
                    in: signature.returnType,
                    substitution: [TypeVarID(rawValue: 0): argument],
                    typeVarBySymbol: sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
                )
                guard case let .classType(nominal) = sema.types.kind(of: expected) else {
                    Issue.record("Expected real JVM Comparator nominal")
                    continue
                }
                #expect(nominal.classSymbol == owner)
                #expect(sema.bindings.exprType(for: call) == expected)
            }
        }
    }

    @Test
    func jvmComparatorOrderBoundsAndArityUseOrdinaryDiagnostics() throws {
        try withWorkspace { root in
            let ctx = try comparatorOrderContext(source: """
                import kotlin.comparisons.*
                class NoOrder
                fun bad(): Comparator<NoOrder> = naturalOrder<NoOrder>()
                fun badReverse(): Comparator<NoOrder> = reverseOrder<NoOrder>()
                fun wrongCount(): Comparator<Int> = naturalOrder<Int, Int>()
                fun wrongCountReverse(): Comparator<Int> = reverseOrder<Int, Int>()
                """, root: root)
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.filter { $0.code == "KSWIFTK-SEMA-BOUND" }.count == 2)
            #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0002" }.count == 2)
            #expect(errors.count == 4)
            #expect(errors.allSatisfy { $0.primaryRange != nil })
            let sema = try #require(ctx.sema)
            let calls = try comparatorOrderCalls(ctx)
            #expect(calls.count == 4)
            for call in calls {
                #expect(sema.bindings.callBinding(for: call) == nil)
                #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
            }
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func jvmComparatorOrderExecutesDeclaredFactories(mode: EmitMode) throws {
        try withWorkspace { root in
            let source = """
                import kotlin.comparisons.*
                fun main() {
                    val natural: Comparator<Int> = naturalOrder<Int>()
                    val reverse: Comparator<Int> = reverseOrder<Int>()
                    val inferred: Comparator<Int> = naturalOrder()
                    val inferredReverse: Comparator<Int> = reverseOrder()
                    println(natural.compare(1, 2))
                    println(reverse.compare(1, 2))
                    println(inferred.compare(1, 2))
                    println(inferredReverse.compare(1, 2))
                }
                """
            let compiled = try compile(source, root: root, mode: mode)
            try #require(compiled.0 == 0, "\(compiled.1)")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let runtime = try m11Runtime()
            let actual = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(actual.exitCode == 0, "\(actual.stderr)")
            #expect(actual.stdout == "-1\n1\n-1\n1\n")
            let official = try jvmTool("kotlinc", ["hello.kt", "-d", "reference.jar"], root: root)
            try #require(official.exitCode == 0, "\(official.stderr)")
            let oracle = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(oracle.exitCode == 0)
            #expect(oracle.stdout == actual.stdout)
        }
    }
}
#endif
