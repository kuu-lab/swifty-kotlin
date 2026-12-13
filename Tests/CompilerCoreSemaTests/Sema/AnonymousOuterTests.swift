#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct AnonymousObjectInapplicableOuterMemberTests {
    @Test
    func stdlibRunHasCallBindingInsideObjectMember() throws {
        let source = """
        interface Delegate { fun invoke() }
        class Token(val value: Int)
        class Probe {
         fun run() {
          val first = Token(1)
          val second = Token(2)
          fun consume() {
           println(first.value)
           val delegate = object : Delegate {
            override fun invoke() {
             run { println(first.value); println(second.value) }
            }
           }
           delegate.invoke()
          }
          consume()
         }
        }
        fun main() { Probe().run() }
        """
        let declarations = """
        package kotlin
        fun <R> run(block: () -> R): R = block()
        fun <T, R> T.run(block: T.() -> R): R = block()
        fun println(value: Int) {}
        """
        let ctx = try semaContext(from: [source, declarations], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "run", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map(ctx.interner.resolve) == ["kotlin", "run"])
    }

    @Test(arguments: ["run", "choose"])
    func inapplicableOuterMemberDoesNotHideTopLevelFunction(_ name: String) throws {
        let source = """
        fun \(name)(block: () -> Unit) { block() }
        class Probe {
            fun \(name)() {
                fun consume() {
                    val delegate = object {
                        fun invoke() { \(name) { } }
                    }
                    delegate.invoke()
                }
                consume()
            }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let topLevel = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == topLevel })
    }
}

@Suite
struct AnonymousObjectExposureTests {
    @Test(arguments: ["public", "internal", "private"])
    func inferredFunctionExposesAnonymousMembersOnlyWhenPrivate(visibility: String) throws {
        try withTemporaryFile(contents: """
        \(visibility) fun make() = object { val value = 42 }
        fun use(): Int = make().value
        """) { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(context)
            #expect(context.diagnostics.hasError == (visibility != "private"))
        }
    }

    @Test(arguments: ["public", "private"])
    func nestedAnonymousTypesFollowTheAPIsVisibility(visibility: String) throws {
        for (body, access) in [("Box(object { val answer = 42 })", "make().value.answer"), ("{ object { val answer = 42 } }", "make()().answer")] {
            try withTemporaryFile(contents: """
            class Box<T>(val value: T)
            \(visibility) fun make() = \(body)
            fun use(): Int = \(access)
            """) { path in
                let context = makeCompilationContext(inputs: [path], includeStdlib: false)
                try runSema(context)
                #expect(context.diagnostics.hasError == (visibility != "private"))
            }
        }
    }

    @Test
    func publicPropertyAndFunctionExposeTheirGenericSupertype() throws {
        let context = try semaContext(
            from: """
        interface Getter<T> { fun get(): T }
        fun <T> make(value: T) = object: Getter<T> { override fun get(): T = value }
        class Holder { val value = object: Getter<Int> { override fun get(): Int = 42 } }
        fun use(): Int = make(Holder().value.get()).get()
        """,
            includeStdlib: false
        )
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}

@Suite
struct AnonymousObjectMemberExtensionReceiverTests {
    @Test
    func extensionThisUsesDeclaredReceiverInAnonymousOverride() throws {
        let ctx = try kirContext(from: """
        interface Unsafe { fun String.emit() }

        class Named : Unsafe {
            fun namedDispatch(): Int = 1

            override fun String.emit() {
                val receiver: String = this
                val dispatch: Int = namedDispatch()
            }
        }

        fun String.topLevelExtension() {
            val receiver: String = this
        }

        class Owner(val out: Appendable) {
            val target = object : Unsafe {
                fun objectDispatch(): Int = 2

                override fun String.emit() {
                    out.append(this)
                    val receiver: String = this
                    val dispatch: Int = objectDispatch()
                }

                fun regular() {
                    val receiver: Unsafe = this
                    val dispatch: Int = objectDispatch()
                }
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct AnonymousExtensionFunctionTests {
    @Test
    func anonymousExtensionFunctionResolvesReceiverFunctionType() throws {
        let context = try semaContext(
            from: """
        fun probe(): Int.() -> String = fun Int.(): String { return "OK" }
        fun control(): Int.() -> String = { "OK" }
        """,
            includeStdlib: true
        )
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func extensionFunctionFakeOverrideOriginalFixtureSema() throws {
        let context = try semaContext(
            from: """
        open class Base {
            open val <T> (Int.() -> T).bar: T
                get() = this(1)
            open fun <T> (Int.() -> T).foo(): T { return this(1) }
        }

        class A : Base() {
            fun test(): String {
                val a = fun Int.(): String { return "O" }.bar
                val b = fun Int.(): String { return "K" }.foo()
                return a + b
            }
        }

        fun box(): String {
            return A().test()
        }
        """,
            includeStdlib: true
        )
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}

@Suite
struct AnonymousFunctionBlockTrailingExpressionTests {
    @Test
    func anonymousFunctionIsLambdaBlockTrailingExpression() throws {
        let context = try semaContext(
            from: """
        fun <T> block(block: () -> T): T = block()
        fun foo() {}

        fun original(): () -> Unit = block { fun(): Unit { foo() } }
        fun nested(): () -> (() -> Int) = { fun (): Int { return 1 } }
        fun namedLocal(): () -> Int = {
            fun local() = 2
            local()
        }
        fun anonymousReturn(): () -> (() -> Int) = { fun(): Int { return 3 } }
        fun initializer() {
            val value: () -> Int = fun (): Int { return 4 }
        }
        fun nestedLambda(): () -> (() -> Int) = { { 5 } }
        """,
            includeStdlib: false
        )
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let anonymousFunctions = sema.symbols.allSymbols().filter {
            $0.kind == .function && $0.flags.contains(.anonymousFunction)
        }
        #expect(anonymousFunctions.count == 4)
        #expect(anonymousFunctions.allSatisfy {
            sema.symbols.isAnonymousFunction($0.id, interner: context.interner)
        })
    }
}

@Suite
struct OuterExtensionReceiverCallTests {
    @Test(arguments: ["expect abstract class", "class"])
    func extensionCallInsideBuildStringUsesOuterReceiver(declaration: String) throws {
        let ctx = makeContext("""
        class Source
        interface Appendable
        class StringBuilder : Appendable
        fun buildString(capacity: Int, block: StringBuilder.() -> Unit): String {
            StringBuilder().block()
            return ""
        }
        \(declaration) CD
        internal fun CD.decodeImpl(input: Source, out: Appendable, max: Int): Int = 0
        fun CD.decode2(input: Source, max: Int = 1): String = buildString(1) {
            decodeImpl(input, this, max)
        }
        """)
        try runSema(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-MPP-UNRESOLVED" }, "Unexpected diagnostics: \(errors)")
        #expect(declaration.hasPrefix("expect") ? errors.count == 1 : errors.isEmpty)
        let sema = try #require(ctx.sema)
        let callee = try #require(ctx.symbol("decodeImpl"))
        let call = try #require(sema.bindings.callBindings.first { $0.value.chosenCallee == callee }?.key)
        #expect(sema.bindings.implicitReceiverOuterReceiver(for: call) != nil)
    }

    @Test func nestedReceiverLambdaCapturesOuterExtensionReceiver() throws {
        let ctx = makeContext("""
        class Decoder(val value: Int)
        class Buffer
        fun withBuffer(block: Buffer.() -> Unit) { Buffer().block() }
        fun Buffer.nested(block: String.() -> Unit) { "inner".block() }
        fun Decoder.decodeImpl(max: Int): Int = value + max
        fun Decoder.decode(max: Int) = withBuffer {
            nested { decodeImpl(max) }
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let callee = try #require(ctx.symbol("decodeImpl"))
        let caller = try #require(ctx.symbol("decode"))
        let call = try #require(sema.bindings.callBindings.first { $0.value.chosenCallee == callee }?.key)
        let receiver = try #require(sema.bindings.implicitReceiverOuterReceiver(for: call))
        #expect(receiver == SyntheticSymbolScheme.receiverParameterSymbol(for: caller))
        #expect(sema.bindings.captureSymbolsByExpr.values.contains { $0.contains(receiver) })
    }

    @Test func incompatibleOuterReceiverStillRejectsExtensionCall() throws {
        let ctx = makeContext("""
        class Decoder
        class Other
        class Buffer
        fun withBuffer(block: Buffer.() -> Int): Int = Buffer().block()
        fun Decoder.decodeImpl(max: Int): Int = max
        fun Other.decode(max: Int): Int = withBuffer { decodeImpl(max) }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }

    @Test func innermostApplicableReceiverKeepsPrecedence() throws {
        let ctx = makeContext("""
        class Decoder
        fun withString(block: String.() -> String): String = "inner".block()
        fun Decoder.decodeImpl(max: Int): Int = max
        fun String.decodeImpl(max: Int): String = this
        fun Decoder.decode(max: Int) = withString { decodeImpl(max) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let call = try #require(sema.bindings.callBindings.first {
            sema.symbols.symbol($0.value.chosenCallee)?.name == ctx.interner.intern("decodeImpl")
        })
        let signature = try #require(sema.symbols.functionSignature(for: call.value.chosenCallee))
        #expect(signature.returnType == sema.types.stringType)
        #expect(sema.bindings.implicitReceiverOuterReceiver(for: call.key) == nil)
    }

    @Test func loweredCallPassesCapturedDecoderReceiver() throws {
        let ctx = makeContext("""
        class Decoder(val value: Int)
        class Buffer
        fun withBuffer(block: Buffer.() -> Int): Int = Buffer().block()
        fun Decoder.decodeImpl(max: Int): Int = value + max
        fun Decoder.decode(max: Int): Int = withBuffer { decodeImpl(max) }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let decoder = try #require(ctx.symbol("Decoder"))
        let callee = try #require(ctx.symbol("decodeImpl"))
        let calls = findAllKIRFunctions(in: module).flatMap(\.body).compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                  symbol == callee else { return nil }
            return arguments
        }
        #expect(calls.count == 1)
        let arguments = try #require(calls.first)
        #expect(arguments.count == 2)
        let receiver = try #require(arguments.first)
        let receiverType = try #require(module.arena.exprType(receiver))
        #expect(sema.types.kind(of: receiverType) == .classType(ClassType(
            classSymbol: decoder, args: [], nullability: .nonNull
        )))
    }

    @Test func ambiguousOuterExtensionsRemainAmbiguous() throws {
        let ctx = makeContext("""
        interface Left
        interface Right
        class Decoder : Left, Right
        fun withString(block: String.() -> Int): Int = "inner".block()
        fun Left.decodeImpl(max: Int): Int = max
        fun Right.decodeImpl(max: Int): Int = max
        fun Decoder.decode(max: Int) = withString { decodeImpl(max) }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0003" })
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }

    @Test func dslMarkerHiddenOuterReceiverRemainsInaccessible() throws {
        let ctx = makeContext("""
        annotation class DslMarker
        @DslMarker annotation class Marker
        @Marker class Decoder
        @Marker class Buffer
        fun withBuffer(block: Buffer.() -> Int): Int = Buffer().block()
        private fun Decoder.decodeImpl(): Int = 1
        fun Decoder.decode(): Int = withBuffer { decodeImpl() }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "DSL-hidden receiver access must be rejected")
        let sema = try #require(ctx.sema)
        let callee = try #require(ctx.symbol("decodeImpl"))
        #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == callee })
    }

    @Test func equivalentInheritedMembersStillResolve() throws {
        let ctx = makeContext("""
        interface Left { fun decodeImpl(max: Int): Int }
        interface Right { fun decodeImpl(max: Int): Int }
        abstract class Decoder : Left, Right
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let decoder = try #require(ctx.symbol("Decoder"))
        let candidates = try ["Left", "Right"].map { owner in
            try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(owner), ctx.interner.intern("decodeImpl")]))
        }
        let resolved = OverloadResolver().resolveCall(
            candidates: candidates,
            call: CallExpr(
                range: makeRange(start: 0, end: 1),
                calleeName: ctx.interner.intern("decodeImpl"),
                args: [CallArg(type: sema.types.intType)]
            ),
            expectedType: nil,
            implicitReceiverType: sema.types.make(.classType(ClassType(
                classSymbol: decoder, args: [], nullability: .nonNull
            ))),
            ctx: sema
        )
        #expect(resolved.diagnostic == nil)
        #expect(resolved.chosenCallee != nil)
    }

    /// KUU-4495: a `with(null as String?)` receiver is nearer than the outer
    /// `String` extension receiver but cannot supply a `String` extension —
    /// Kotlin resolves the call on the outer receiver instead.
    @Test func nullableReceiverScopeFallsThroughToOuterExtensionReceiver() throws {
        let ctx = makeContext("""
        interface Reader { fun read(): Int }
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun String.firstCode(): Int = 1
        fun String.viaNullable(): Int = scopeOf(null as String?) { firstCode() }
        fun String.viaObjectLiteral(): Reader = scopeOf(null as String?) {
            object : Reader {
                override fun read(): Int = firstCode()
            }
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let callee = try #require(ctx.symbol("firstCode"))
        let caller = try #require(ctx.symbol("viaNullable"))
        let expectedReceiver = SyntheticSymbolScheme.receiverParameterSymbol(for: caller)
        #expect(sema.bindings.callBindings.contains { binding in
            binding.value.chosenCallee == callee
                && sema.bindings.implicitReceiverOuterReceiver(for: binding.key) == expectedReceiver
        })
    }

    /// The fall-through only rejects nullability mismatches: a nullable
    /// extension receiver is still supplied by a nullable implicit receiver.
    @Test func nullableReceiverStillMatchesNullableExtension() throws {
        let ctx = makeContext("""
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun String?.firstCode(): Int = 1
        fun viaNullable(): Int = scopeOf(null as String?) { firstCode() }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    /// Qualified calls on a nullable receiver still require a safe call.
    @Test func explicitNullableReceiverStillRejectsNonNullExtension() throws {
        let ctx = makeContext("""
        fun String.firstCode(): Int = 1
        fun viaNullable(s: String?): Int = s.firstCode()
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }

    // These fixtures isolate receiver resolution; the diff case covers the full stdlib path.
    private func makeContext(_ source: String) -> CompilationContext {
        let path = "/virtual/outer-extension-receiver.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
}
#endif
