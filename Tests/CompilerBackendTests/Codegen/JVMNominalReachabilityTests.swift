#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct JVMNominalReachabilityTests {
    private func frontend(_ source: String) -> FrontendResult {
        let path = "/virtual/NominalReachability.kt"
        let options = CompilerOptions(
            moduleName: "NominalReachability",
            inputs: [path],
            outputPath: "/virtual/classes",
            emit: .jvmClass,
            target: .hostDefault(),
            includeStdlib: false
        )
        return CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
    }

    @Test
    func unusedCatalogInlineObjectsDoNotPoisonNoStdlibJVMEmission() throws {
        let result = frontend("fun answer(): Int = 42")
        try #require(!result.context.diagnostics.hasError, "\(result.diagnostics)")
        let program = try #require(result.context.jvmProgram)
        #expect(!program.classes.contains { $0.interfaces.contains("kotlin/collections/Grouping") })
        #expect(program.functions.contains { $0.reference.name == "answer" })
    }

    @Test
    func userLocalAndDefaultObjectNominalsAreStillPrepared() throws {
        let result = frontend("""
        interface Value { fun value(): Int }
        fun defaulted(value: Value = object : Value {
            override fun value(): Int = 41
        }): Int = value.value()
        fun answer(): Int {
            class Local(val value: Int)
            return defaulted() + Local(1).value
        }
        """)
        try #require(!result.context.diagnostics.hasError, "\(result.diagnostics)")
        let program = try #require(result.context.jvmProgram)
        #expect(program.classes.contains { $0.name.contains("Local") })
        #expect(program.classes.contains { $0.interfaces.contains("Value") })
    }

    @Test
    func selectedCatalogInlineObjectStillParticipatesInJVMPreparation() throws {
        let result = frontend("""
        fun adapt(iterator: () -> Iterator<Int>): Iterable<Int> =
            Iterable { iterator() }
        """)
        try #require(!result.context.diagnostics.hasError, "\(result.diagnostics)")
        let program = try #require(result.context.jvmProgram)
        #expect(program.classes.contains { $0.interfaces.contains("java/lang/Iterable") })
        #expect(!program.classes.contains { $0.interfaces.contains("kotlin/collections/Grouping") })
    }

    @Test
    func selectedResidualGroupingObjectIsInNominalReachabilityClosure() throws {
        // This consumer really selects the residual inline body. It has no
        // Grouping runtime on its explicit classpath, so inspect the semantic
        // reachability closure separately from JVM supertype validation.
        let result = frontend("""
        fun group(values: Sequence<Int>) = values.groupingBy { it }
        """)
        let ast = try #require(result.context.ast)
        _ = try #require(result.context.sema)
        let builder = try JVMProgramBuilder(context: result.context)
        try builder.prepareTextLibrary()
        let selected = builder.nominalPreparationExpressionIDs()
        #expect(selected.contains { id in
            guard case .objectLiteral = ast.arena.expr(id),
                  let file = ast.arena.exprRange(id)?.start.file else { return false }
            return result.context.sourceManager.path(of: file)
                == "<kswiftk-jvm>/sequence-grouping-by-common.kt"
        })
    }

    @Test
    func ordinaryPublicInlineCallableReferenceDoesNotPrepareFacadeBodyObject() throws {
        let result = frontend("""
        fun reference(values: Sequence<Int>): ((Int) -> Int) -> Grouping<Int, Int> =
            values::groupingBy
        """)
        let ast = try #require(result.context.ast)
        let sema = try #require(result.context.sema)
        let builder = try JVMProgramBuilder(context: result.context)
        try builder.prepareTextLibrary()
        let reference = try #require(ast.arena.exprs.indices.map {
            ExprID(rawValue: Int32($0))
        }.first { id in
            guard case .callableRef = ast.arena.expr(id),
                  let file = ast.arena.exprRange(id)?.start.file else { return false }
            return result.context.sourceManager.origin(of: file) == .user
        })
        let symbol = try #require(sema.bindings.callableReferenceBinding(for: reference)?.chosenCallee
            ?? sema.bindings.identifierSymbol(for: reference))
        let declaration = try #require(builder.inlineDeclarations[symbol])
        #expect(result.context.sourceManager.path(of: declaration.range.start.file)
            == "<kswiftk-jvm>/sequence-grouping-by-common.kt")
        #expect(!declaration.annotations.contains { KnownCompilerAnnotation.inlineOnly.matches($0.name) })
        #expect(sema.symbols.functionSignature(for: symbol)?.reifiedTypeParameterIndices.isEmpty == true)
        let selected = builder.nominalPreparationExpressionIDs()
        #expect(!selected.contains { id in
            guard case .objectLiteral = ast.arena.expr(id),
                  let file = ast.arena.exprRange(id)?.start.file else { return false }
            return result.context.sourceManager.path(of: file)
                == "<kswiftk-jvm>/sequence-grouping-by-common.kt"
        })
    }
}
#endif
