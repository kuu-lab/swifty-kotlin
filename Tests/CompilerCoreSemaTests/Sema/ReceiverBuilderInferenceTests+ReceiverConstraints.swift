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
        fun named() = gather { send(value = "named") }
        fun explicitNamed() = gather { this.send(value = 7) }
        fun expected(): String = gather { send(value = "expected") }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        let sema = try #require(ctx.sema)
        for name in ["implicit", "explicit", "nested", "enclosed", "shadowed", "named", "explicitNamed", "expected"] {
            let fn = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
            let signature = try #require(sema.symbols.functionSignature(for: fn))
            let expected = ["shadowed", "explicitNamed"].contains(name) ? sema.types.intType : sema.types.stringType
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

#if canImport(Testing)
import TestStdlibCache

extension ReceiverBuilderInferenceTests {
    @Test func nestedGenericReceiverCallDoesNotChangeBuilderInference() throws {
        let source = """
        class Buildee<T> {
            var r: T? = null
            fun yield(arg: T) { r = arg }
        }
        fun <T> build(instructions: Buildee<T>.() -> Unit): Buildee<T> =
            Buildee<T>().apply(instructions)
        class Logger { fun error() { throw RuntimeException("") } }
        fun <T> logger(arg: T): Logger = Logger()
        fun main() {
            val b = build {
                if ("".hashCode() == 0) {
                    yield("OK")
                } else {
                    logger(this).error(atLeast: true)
                }
            }
        }
        """
        try withTemporaryFile(contents: source) { path in
            TestStdlibCache.shared.prepare()
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, allowDefaultStdlibLibrary: true)
            try runToLowering(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
            let kir = try #require(ctx.kir)
            let kirDump = kir.dump(interner: ctx.interner, symbols: ctx.sema?.symbols)
            let sequenceBuilderYields = kirDump.split(separator: "\n").filter {
                $0.contains("__kk_sequence_builder_yield")
            }
            #expect(
                sequenceBuilderYields.isEmpty,
                "Builder class yield was lowered as a sequence yield: \(sequenceBuilderYields.joined(separator: "\n"))"
            )
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let loggerCalls = allExprIDs(in: ast, path: path, ctx: ctx) { exprID, expr in
                guard case let .call(calleeID, _, _, _) = expr,
                      case let .nameRef(name, _) = ast.arena.expr(calleeID)
                else { return false }
                return ctx.interner.resolve(name) == "logger"
                    && sema.bindings.callBinding(for: exprID) != nil
            }
            #expect(loggerCalls.count == 1)
            let loggerCall = try #require(loggerCalls.first)
            let loggerBinding = try #require(sema.bindings.callBinding(for: loggerCall))
            #expect(loggerBinding.substitutedTypeArguments.count == 1)
            let loggerArgument = try #require(loggerBinding.substitutedTypeArguments.first)
            guard case let .classType(builderType) = sema.types.kind(of: loggerArgument),
                  let buildee = sema.symbols.symbol(builderType.classSymbol)
            else {
                #expect(Bool(false), "Expected logger to receive the inferred Buildee receiver")
                return
            }
            #expect(ctx.interner.resolve(buildee.name) == "Buildee")
            let yieldCalls = allExprIDs(in: ast, path: path, ctx: ctx) { exprID, expr in
                guard case let .call(calleeID, _, _, _) = expr,
                      case let .nameRef(name, _) = ast.arena.expr(calleeID)
                else { return false }
                return ctx.interner.resolve(name) == "yield"
                    && sema.bindings.callBinding(for: exprID) != nil
            }
            #expect(yieldCalls.count == 1)
            let yieldCall = try #require(yieldCalls.first)
            let yieldBinding = try #require(sema.bindings.callBinding(for: yieldCall))
            let yieldSymbol = try #require(sema.symbols.symbol(yieldBinding.chosenCallee))
            #expect(yieldSymbol.fqName == [
                ctx.interner.intern("Buildee"),
                ctx.interner.intern("yield"),
            ])
            let yieldedType = try #require(yieldBinding.substitutedTypeArguments.first)
            #expect(builderType.args == [.invariant(yieldedType)])
        }
    }

    @Test func extensionPropertyReceiverRejectsConflictingExpectedBuilderType() throws {
        let ctx = try semaContext(
            from: """
        class Buildee<T>
        fun <FT> build(instructions: Buildee<FT>.() -> Unit): Buildee<FT> = null as Buildee<FT>
        class UserKlass
        val Buildee<UserKlass>.typeInfo: Unit get() = Unit
        fun box() { val wrong: Buildee<Int> = build { this.typeInfo } }
        """,
            expecting: [.error(atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.hasError)
    }

    @Test func competingExtensionPropertyReceiversDoNotChooseAnArbitraryBuilderType() throws {
        let ctx = try semaContext(
            from: """
        class Buildee<T>
        fun <FT> build(instructions: Buildee<FT>.() -> Unit): Buildee<FT> = null as Buildee<FT>
        val Buildee<Int>.typeInfo: Unit get() = Unit
        val Buildee<String>.typeInfo: Unit get() = Unit
        fun box() { build { this.typeInfo } }
        """,
            expecting: [.error(atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.hasError)
    }
}
#endif
