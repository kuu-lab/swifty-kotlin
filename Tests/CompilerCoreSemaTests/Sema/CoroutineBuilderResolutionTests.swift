#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineBuilderResolutionTests {}

extension CoroutineBuilderResolutionTests {
    @Test(arguments: ["", "package unrelated\n"])
    func flowBuilderRequiresVisibleDeclaration(package: String) throws {
        let ctx = makeContextFromSource(
            package + "fun probe(): Any = flow<Int> { emit(1) }",
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        try #require(errors.count == 1)
        #expect(errors[0].code == "KSWIFTK-SEMA-0023")
        #expect(errors[0].message == "Unresolved function 'flow'.")
    }

    @Test(arguments: [
        "import kotlinx.coroutines.flow.Flow\nimport kotlinx.coroutines.flow.flow",
        "import kotlinx.coroutines.flow.*",
        "package kotlinx.coroutines.flow",
    ])
    func visibleFlowBuilderRetainsTypedResult(header: String) throws {
        let ctx = try semaContext(
            from: header + "\nfun probe(): Flow<Int> = flow<Int> { emit(1) }",
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        let (sema, call) = try flowCall(in: ctx, path: ctx.inputPath())
        #expect(sema.bindings.flowElementType(forExpr: call) == sema.types.intType)
    }

    @Test
    func ordinaryFlowLookalikeKeepsReceiverAndSelectedDeclaration() throws {
        let ctx = try semaContext(from: """
        class FakeScope { fun emit(value: Int): Int = value + 1 }
        fun flow(block: FakeScope.() -> Int): Int = FakeScope().block()
        fun probe(): Int = flow { this.emit(1) }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let (sema, call) = try flowCall(in: ctx, path: ctx.inputPath())
        #expect(sema.bindings.exprType(for: call) == sema.types.intType)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName == ["flow"].map(ctx.interner.intern))
        #expect(sema.bindings.flowElementType(forExpr: call) == nil)
    }

    private static let flowDeclarations = """
    package kotlinx.coroutines.flow

    interface FlowCollector<in T> {
        suspend fun emit(value: T)
    }
    suspend fun <T> emitAll(flow: Flow<T>) {}
    """

    @Test
    func selectsBuilderElements() throws {
        let cases = [
            ("fun result() = flow { }", "Any"),
            ("fun result(): Flow<*> = flow { }", "Any"),
            ("fun result(): Flow<*> = flow { emit(1) }", "Int"),
            ("fun result(): Flow<Any> = flow<Long> { emit(1) }", "Long"),
            ("fun result(): Flow<Long> = flow { emit(1) }", "Long"),
            ("fun result(source: Flow<String>) = flow { emitAll(source) }", "String"),
            ("fun result(source: Flow<*>) = flow { emitAll(source); emit(1) }", "Int"),
            ("fun result(source: Flow<String>) = flow { emitAll(source); emit(1) }", "Any"),
        ]
        let sources = cases.enumerated().map { index, testCase in
            """
            package testcase\(index)
            import kotlinx.coroutines.flow.*
            \(testCase.0)
            """
        }
        let ctx = try semaContext(from: sources + [Self.flowDeclarations], includeStdlib: false)
        for (index, (declaration, expectedElement)) in cases.enumerated() {
            let (sema, call) = try flowCall(in: ctx, path: ctx.options.inputs[index])
            let elementType = try #require(sema.bindings.flowElementType(forExpr: call))
            #expect(sema.types.renderType(elementType) == expectedElement, "\(declaration)")
        }
    }

    @Test
    func nestedFlowCollectorShadowsBuilderEmit() throws {
        let ctx = try semaContext(from: ["""
        import kotlinx.coroutines.flow.*

        fun withCollector(receiver: FlowCollector<String>, block: suspend FlowCollector<String>.() -> Unit) {}

        class Enclosing {
            fun emit(value: Int) {}

            fun result(other: FlowCollector<String>) = flow {
                withCollector(other) { emit("other") }
                emit(1)
            }
        }
        """, Self.flowDeclarations], includeStdlib: false)
        let path = ctx.options.inputs[0]
        let (sema, call) = try flowCall(in: ctx, path: path)
        #expect(sema.bindings.flowElementType(forExpr: call) == sema.types.intType)

        let ast = try #require(ctx.ast)
        let emits = unqualifiedCalls(named: "emit", in: ast, path: path, ctx: ctx)
        #expect(emits.count == 2)
        let boundEmits = emits.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
        let callee = try #require(boundEmits.first)
        #expect(boundEmits.count == 1)
        #expect(sema.symbols.symbol(callee)?.fqName.map(ctx.interner.resolve) == [
            "kotlinx", "coroutines", "flow", "FlowCollector", "emit",
        ])
    }

    private func flowCall(in ctx: CompilationContext, path: String) throws -> (SemaModule, ExprID) {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = unqualifiedCalls(named: "flow", in: ast, path: path, ctx: ctx)
        #expect(calls.count == 1)
        return (sema, try #require(calls.first))
    }

    private func unqualifiedCalls(
        named name: String, in ast: ASTModule, path: String, ctx: CompilationContext
    ) -> [ExprID] {
        allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(calleeName) == name
        }
    }
}

extension CoroutineBuilderResolutionTests {
    private static let residualSequenceSource = """
    package kotlin.sequences

    interface Sequence<out T>
    interface SequenceScope<in T> {
        suspend fun yield(value: T)
    }
    fun <T> sequence(block: suspend SequenceScope<T>.() -> Unit): Sequence<T> = null!!
    fun <T> iterator(block: suspend SequenceScope<T>.() -> Unit): kotlin.collections.Iterator<T> = null!!
    """

    private static let residualCollectionsSource = """
    package kotlin.collections

    interface Iterator<out T>
    """

    @Test
    func residualSequenceFactoryUsesReceiverBuilderInferenceInJVMMode() throws {
        let ctx = try makeJVMContext("""
        fun build() {
            sequence { yield(1) }
        }
        """)
        let sema = try #require(ctx.sema)
        let sequenceCalls = try callBindings(to: ["kotlin", "sequences", "sequence"], in: ctx)
        #expect(sequenceCalls.count == 1, "Expected one resolved stdlib sequence call")
        #expect(sequenceCalls.allSatisfy { sema.bindings.callBinding(for: $0)?.substitutedTypeArguments == [sema.types.intType] })
    }

    @Test
    func residualIteratorFactoryUsesReceiverBuilderInferenceInJVMMode() throws {
        let ctx = try makeJVMContext("""
        fun build() {
            iterator { yield(1) }
        }
        """)
        let iteratorCalls = try callBindings(to: ["kotlin", "sequences", "iterator"], in: ctx)
        #expect(iteratorCalls.count == 1, "Expected one resolved stdlib iterator call")
        let sema = try #require(ctx.sema)
        #expect(iteratorCalls.allSatisfy { sema.bindings.callBinding(for: $0)?.substitutedTypeArguments == [sema.types.intType] })
    }

    @Test
    func localShadowBypassesResidualFactoryInterception() throws {
        let ctx = try makeJVMContext("""
        fun build() {
            val sequence: (() -> Unit) -> Unit = { block -> block() }
            sequence { }
        }
        """)
        let stdlibSequenceCalls = try callBindings(to: ["kotlin", "sequences", "sequence"], in: ctx)
        #expect(stdlibSequenceCalls.isEmpty, "A local callable value must disable stdlib builder interception")
    }

    @Test
    func nonSyntheticUserCandidateDisablesResidualFactoryInterception() throws {
        let ctx = try makeJVMContext("""
        fun sequence(block: () -> Unit): Int = 0
        fun build() {
            sequence { }
        }
        """)
        let sema = try #require(ctx.sema)
        let userSequenceCalls = sema.bindings.callBindings.filter { _, binding in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee),
                  ctx.interner.resolve(symbol.name) == "sequence",
                  let site = symbol.declSite
            else { return false }
            return ctx.sourceManager.origin(of: site.start.file) == .user
        }
        #expect(userSequenceCalls.count == 1, "Expected the user sequence candidate to win")
        #expect(userSequenceCalls.allSatisfy { !sema.bindings.isCollectionExpr($0.key) })
    }

    private func makeJVMContext(_ source: String) throws -> CompilationContext {
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        let sequenceFile = ctx.sourceManager.addFile(
            path: "<kswiftk-jvm>/test-sequence-builder.kt",
            contents: Data(Self.residualSequenceSource.utf8),
            origin: .residualStdlib
        )
        let collectionsFile = ctx.sourceManager.addFile(
            path: "<kswiftk-jvm>/test-collections.kt",
            contents: Data(Self.residualCollectionsSource.utf8),
            origin: .residualStdlib
        )
        ctx.jvmStdlibDeclarationFiles.formUnion([sequenceFile, collectionsFile])
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        return ctx
    }

    private func callBindings(to fqName: [String], in ctx: CompilationContext) throws -> [ExprID] {
        let sema = try #require(ctx.sema)
        return sema.bindings.callBindings.compactMap { expr, binding in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.fqName.map(ctx.interner.resolve) == fqName
            else { return nil }
            return expr
        }
    }
}

@Suite
struct FlowBuilderInferenceTests {
    @Test(arguments: [false, true])
    func explicitTransformBindsEmitAfterBuilderInference(throwsAfterEmit: Bool) throws {
        let source = """
        import kotlinx.coroutines.flow.*
        fun demo(source: Flow<Int>): Flow<Int> = source.transform<Int, Int> {
            emit(it)
            \(throwsAfterEmit ? "throw RuntimeException(\"after-emit\")" : "Unit")
        }
        """
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: CompilerOptions.defaultStdlibLibraryPath, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let emits = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(name) == "emit"
        }
        #expect(emits.count == 1)
        let emit = try #require(emits.first)
        let binding = try #require(sema.bindings.callBinding(for: emit))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == [
            "kotlinx", "coroutines", "flow", "FlowCollector", "emit",
        ])
        #expect(sema.bindings.exprType(for: emit) == sema.types.unitType)
        guard case let .call(_, _, args, _) = ast.arena.expr(emit),
              let emitted = args.first?.expr
        else {
            Issue.record("Expected the finalized emit argument")
            return
        }
        #expect(sema.bindings.exprType(for: emitted) == sema.types.intType)
    }

    @Test
    func transformInfersOutputTypeFromCollectorEmit() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.*

        fun demo() {
            val result = flowOf(1, 2).transform { emit(it) }
            val checked: Flow<Int> = result
        }
        """, includeStdlib: true)
        let diagnostics = ctx.diagnostics.diagnostics.map { "\($0.code): \($0.message)" }.joined(separator: "\n")
        #expect(!ctx.diagnostics.hasError, "Diagnostics: \(diagnostics)")
    }

    @Test(arguments: [
        "flow { emit(1) }.collect { value -> accept(value) }",
        "val result = flow { val value = identity(1); emit(value); emit(2) }; result.collect { accept(it) }",
        "flow { if (true) emit(1) else emit(2) }.collect { accept(it) }",
        "flow { flowOf(1, 2).collect { emit(it) } }.collect { accept(it) }",
        "flow { emitAll(flowOf(1, 2)) }.collect { accept(it) }",
        "flow { val nested = flow { emit(\"nested\") }; emit(1) }.collect { accept(it) }",
        "val result: Flow<Int> = flow { emit(1) }; result.collect { accept(it) }",
        "flow<Int> { emit(1) }.collect { accept(it) }",
        "flow { with(Sink()) { emit(\"sink\") }; emit(1) }.collect { accept(it) }",
        "class S { fun emit(v: Int) {}; fun f() = flow { emit(1) } }; S().f().collect { accept(it) }",
    ])
    func infersIntForCollectorForwarding(_ statement: String) throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.*
        import kotlinx.coroutines.runBlocking
        fun accept(value: Int) {}
        class Sink { fun emit(value: String) {} }
        fun <T> identity(value: T): T = value
        fun main() = runBlocking { \(statement) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func bindsInferredFlowElementType() throws {
        let source = """
        import kotlinx.coroutines.flow.*
        fun result() = flow { emit(1) }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == KnownCompilerNames(interner: ctx.interner).flow
        }
        let call = try #require(calls.first)
        #expect(sema.bindings.flowElementType(forExpr: call) == sema.types.intType)
        let type = try #require(sema.bindings.exprType(for: call))
        guard case let .classType(classType) = sema.types.kind(of: type) else {
            Issue.record("Expected Flow<Int>, got \(sema.types.renderType(type))")
            return
        }
        #expect(classType.args == [.invariant(sema.types.intType)])
    }

    @Test(arguments: [
        "flow { emit(\"value\") }.collect { acceptString(it) }",
        "flow { emit(null); emit(\"value\") }.collect { acceptNullableString(it) }",
        "flow { emit(1); emit(\"value\") }.collect { acceptAny(it) }",
    ])
    func infersNonIntAndNullableElements(_ statement: String) throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.*
        import kotlinx.coroutines.runBlocking
        fun acceptString(value: String) {}
        fun acceptNullableString(value: String?) {}
        fun acceptAny(value: Any) {}
        fun main() = runBlocking { \(statement) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "flow<Int> { emit(\"wrong\") }",
        "val result: Flow<Int> = flow { emit(\"wrong\") }",
        "flow<Int> { emitAll(flowOf(\"wrong\")) }",
        "flow { emit(1); emit(null) }.collect { accept(it) }",
        "flow { emit(1); emit(\"wrong\") }.collect { accept(it) }",
    ])
    func rejectsIncompatibleElements(_ statement: String) throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.*
        import kotlinx.coroutines.runBlocking
        fun accept(value: Int) {}
        fun main() = runBlocking { \(statement); Unit }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected incompatible Flow element diagnostic")
    }

    @Test
    func explicitElementTypeContextualizesIntegerLiteral() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.*
        import kotlinx.coroutines.runBlocking
        fun accept(value: Long) {}
        fun main() = runBlocking {
            flow<Long> { emit(1) }.collect { accept(it) }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func classEmitMemberDoesNotShadowFlowCollectorEmit() throws {
        let source = """
        import kotlinx.coroutines.flow.*
        class S {
            val log = mutableListOf<Int>()
            fun emit(v: Int) { log.add(v) }
            fun f() = flow { emit(1) }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == KnownCompilerNames(interner: ctx.interner).flow
        }
        let call = try #require(calls.first)
        #expect(sema.bindings.flowElementType(forExpr: call) == sema.types.intType)
    }

    @Test
    func nestedReceiverEmitDoesNotChangeFlowElementType() throws {
        let source = """
        import kotlinx.coroutines.flow.*
        fun accept(value: Int) {}
        class Sink { fun emit(value: String) {} }
        suspend fun check() {
            val result = flow { with(Sink()) { emit("sink") }; emit(14) }
            val typed: Flow<Int> = result
            result.collect { accept(it) }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let flowCalls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == KnownCompilerNames(interner: ctx.interner).flow
        }
        let flowCall = try #require(flowCalls.first)
        #expect(sema.bindings.flowElementType(forExpr: flowCall) == sema.types.intType)

        let emitCalls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(name) == "emit"
        }
        let owners = emitCalls.compactMap { call -> String? in
            guard let binding = sema.bindings.callBinding(for: call),
                  let symbol = sema.symbols.symbol(binding.chosenCallee)
            else { return nil }
            return symbol.fqName.dropLast().map(ctx.interner.resolve).joined(separator: ".")
        }
        #expect(owners == ["Sink"])
    }

    @Test
    func classMemberEmitDoesNotShadowFlowCollectorEmit() throws {
        // The `this` local in scope at `flow { }` stays the enclosing class
        // receiver inside the builder lambda (`syncingImplicitReceiver`
        // restores it over the synthetic Any placeholder). Its `emit` member
        // must not shadow the FlowCollector emission, while `this@S.emit`
        // still reaches the class member.
        let source = """
        import kotlinx.coroutines.flow.*
        class S {
            fun emit(v: Int) {}
            fun f() = flow { emit(1); emit(2) }
            fun g() = flow { this@S.emit(100); emit(3) }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let flowCalls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == KnownCompilerNames(interner: ctx.interner).flow
        }
        #expect(flowCalls.count == 2)
        for flowCall in flowCalls {
            #expect(sema.bindings.flowElementType(forExpr: flowCall) == sema.types.intType)
        }
        // Bare `emit` calls inside the builders are FlowCollector
        // emissions and carry no resolved callee; only the explicit
        // `this@S.emit` member call binds the class member.
        let bareEmitCalls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(name) == "emit"
        }
        #expect(bareEmitCalls.count == 3)
        for emitCall in bareEmitCalls {
            #expect(sema.bindings.callBinding(for: emitCall) == nil)
        }
    }

    @Test
    func topLevelEmitDoesNotShadowFlowCollectorEmit() throws {
        let source = """
        import kotlinx.coroutines.flow.*
        fun emit(v: Int) {}
        fun f() = flow { emit(1) }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == KnownCompilerNames(interner: ctx.interner).flow
        }
        let call = try #require(calls.first)
        #expect(sema.bindings.flowElementType(forExpr: call) == sema.types.intType)
    }
}
#endif
