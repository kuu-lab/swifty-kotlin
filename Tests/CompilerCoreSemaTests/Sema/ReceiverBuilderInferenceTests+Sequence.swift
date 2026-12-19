@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ReceiverBuilderInferenceTests {
    @Test func stdlibSequenceFactoriesCollectReceiverConstraints() throws {
        let source = """
        fun main() {
            val ints = sequence { yield(1) }
            val strings = iterator { yieldAll(listOf("x")) }
            val nested = sequence { yield(sequence { yield(2) }) }
            val explicit = sequence<Long> { yield(3L) }
            val qualified = kotlin.sequences.iterator { yield("qualified") }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { id, _ in
            guard let call = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(call.chosenCallee)
            else { return false }
            let name = symbol.fqName.map(ctx.interner.resolve)
            return name == ["kotlin", "sequences", "sequence"]
                || name == ["kotlin", "sequences", "iterator"]
        }
        let substitutions = calls.compactMap { sema.bindings.callBinding(for: $0)?.substitutedTypeArguments }
        #expect(substitutions.count == 6)
        #expect(substitutions.allSatisfy { $0.count == 1 })
        #expect(substitutions.filter { $0 == [sema.types.intType] }.count == 2)
        #expect(substitutions.filter { $0 == [sema.types.stringType] }.count == 2)
        #expect(substitutions.contains([sema.types.longType]))
        for call in calls {
            let type = try #require(sema.bindings.exprType(for: call))
            guard case let .classType(classType) = sema.types.kind(of: type),
                  case let .invariant(element)? = classType.args.first else {
                Issue.record("Expected declared Sequence<T> or Iterator<T> return")
                continue
            }
            #expect(sema.types.nominalTypeParameterVariances(for: classType.classSymbol) == [.out])
            #expect(sema.bindings.callBinding(for: call)?.substitutedTypeArguments == [element])
        }
    }

    @Test func overloadedSuspendBuilderMembersUseDeclaredParameterShapes() throws {
        let source = """
        class Box<T>(val value: T)
        class Bag<T>(val value: T)
        class Scope<T> {
            suspend fun sendPayload(payload: Box<T>) {}
            suspend fun sendPayload(payload: Bag<T>) {}
        }
        fun <T> gather(block: suspend Scope<T>.() -> Unit): T = null as T

        fun fromBox() = gather { sendPayload(Box("box")) }
        fun fromBag() = gather { this.sendPayload(Bag(7)) }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        let sema = try #require(ctx.sema)
        for (name, expected) in [("fromBox", sema.types.stringType), ("fromBag", sema.types.intType)] {
            let fn = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
            let signature = try #require(sema.symbols.functionSignature(for: fn))
            #expect(signature.returnType == expected)
        }
    }

    @Test func implicitAndExplicitBuilderExtensionsConstrainContravariantReceiver() throws {
        let source = """
        class Sink<in T> { suspend fun send(value: T) {} }
        fun <T> gather(block: suspend Sink<T>.() -> Unit): T = null as T
        fun Sink<String>.provide() {}
        object Host { fun Sink<String>.provideInHost() {} }
        inline fun immediate(block: () -> Unit) { block() }
        inline fun onHost(block: Host.() -> Unit) { Host.block() }
        inline fun onConcrete(block: Sink<String>.() -> Unit) { Sink<String>().block() }

        fun implicit() = gather { provide() }
        fun explicit() = gather { this.provide() }
        fun nested() = gather { immediate { provide() } }
        fun enclosed() = gather { onHost { provideInHost() } }
        fun shadowed() = gather { onConcrete { provide() }; send(1) }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        let sema = try #require(ctx.sema)
        for name in ["implicit", "explicit", "nested", "enclosed", "shadowed"] {
            let fn = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
            let signature = try #require(sema.symbols.functionSignature(for: fn))
            let expected = name == "shadowed" ? sema.types.intType : sema.types.stringType
            #expect(signature.returnType == expected, "\(name)")
        }
    }

    @Test(arguments: ["sequence", "iterator"])
    func userDefinedSequenceBuilderUsesReceiverConstraints(_ name: String) throws {
        let source = """
        class Builder<T> { fun use(block: () -> T) {} }
        fun <R> \(name)(builder: Builder<R>.() -> Unit): R = null as R
        fun main() {
            val result = \(name) { use { 1 } }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(calleeName) == name
        }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        #expect(sema.bindings.exprType(for: call) == sema.types.intType)
        #expect(sema.bindings.callBinding(for: call)?.substitutedTypeArguments == [sema.types.intType])
    }

    @Test(arguments: ["sequence", "iterator"])
    func userDefinedSequenceBuilderReportsUnknownMember(_ name: String) throws {
        let source = """
        class Builder<T> { fun use(block: () -> T) {} }
        fun <R> \(name)(builder: Builder<R>.() -> Unit): R = null as R
        fun main() {
            val result = \(name) { use { 1 }; missingMember() }
        }
        """
        let ctx = try semaContext(
            from: source, expecting: [.error(atLeast: true)],
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.message.contains("missingMember") })
    }
}
