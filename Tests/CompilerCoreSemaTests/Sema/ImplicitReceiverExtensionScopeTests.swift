#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ImplicitReceiverSmartCastPropertyTests {
    @Test(arguments: [
        "if (this is Names) return names; return original",
        "if (this !is Names) return original; return names",
        "return when (this) { is Names -> names; else -> original }",
    ])
    func extensionGetterResolvesNarrowedReceiver(body: String) throws {
        let ctx = try semaContext(from: """
        interface Base { val original: String }
        interface Names { val names: String }
        val Base.read: String
            get() { \(body) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func objectInitializerUsesItsOwnReceiverBeforeOuterThis() throws {
        let ctx = try semaContext(from: """
        class Outer(val value: Int) {
            fun read(): String {
                val obj = object {
                    val value = "inner"
                    val copied: String = value
                }
                return obj.copied
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "if (this is Names) return names; return original",
        "if (this !is Names) return original; return names",
        "if (this is Names) { return names + original }; return original",
        "if (this is Names && names == \"ok\") return names; return original",
    ])
    func narrowedThisResolvesBareProperties(body: String) throws {
        let ctx = try semaContext(from: """
        interface Base { val original: String }
        interface Names { val names: String }
        fun Base.read(): String { \(body) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func narrowedMemberThisResolvesBareTopLevelExtensionProperty() throws {
        let ctx = try semaContext(from: """
        open class Base {
            fun read(): String {
                if (this is Child) return marker
                return "FAIL"
            }
        }
        class Child : Base()
        val Child.marker: String get() = "OK"
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func bareTopLevelExtensionPropertyRejectsUnnarrowedMemberThis() throws {
        let ctx = try semaContext(from: """
        open class Base {
            fun read(): String = marker
        }
        class Child : Base()
        val Child.marker: String get() = "OK"
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.message.contains("marker")
        }, "Expected the un-narrowed Base receiver to reject marker: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "if (this is Names) { val inside = names }; return names",
        "if (this !is Names) return names; return original",
        "if (this is Names) return 1.run { this.names }; return original",
    ])
    func narrowingDoesNotLeakOutsideItsReceiver(body: String) throws {
        let ctx = try semaContext(from: """
        interface Base { val original: String }
        interface Names { val names: String }
        fun Base.read(): String { \(body) }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(ctx.diagnostics.diagnostics.contains { $0.severity == .error && $0.message.contains("names") }, "\(ctx.diagnostics.diagnostics)")
    }

    // KUU-4473: a stable `val` member of the enclosing class smart-casts
    // inside an inline receiver lambda such as `buildString {}`.
    @Test(arguments: [
        // The reported pattern: StringBuilder receiver lambda.
        """
        internal class C(val alias: String?) {
            private val t = buildString {
                if (alias != null) {
                    append(" as ${'$'}{alias.trim()}")
                }
            }
            fun show() = t
        }
        """,
        // Doubly-nested receiver lambdas keep the outer class receiver.
        """
        internal class C(val alias: String?) {
            private val t = buildString {
                with(1) {
                    if (alias != null) {
                        append(alias.trim())
                    }
                }
            }
            fun show() = t
        }
        """,
        // The member-function receiver works the same way as an initializer.
        """
        internal class C(val alias: String?) {
            fun show() = buildString {
                if (alias != null) {
                    append(alias.trim())
                } else {
                    append("none")
                }
            }
        }
        """,
    ])
    func outerClassValMemberSmartCastsInsideReceiverLambda(body: String) throws {
        let ctx = try semaContext(from: body, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    // Unstable properties must not narrow even through the outer receiver.
    @Test(arguments: [
        // `var` can be mutated concurrently — no smart cast.
        """
        internal class C(var alias: String?) {
            private val t = buildString {
                if (alias != null) {
                    append(alias.trim())
                }
            }
            fun show() = t
        }
        """,
        // A custom getter can return a different value per call.
        """
        internal class C(private val raw: String?) {
            val alias: String? get() = raw
            private val t = buildString {
                if (alias != null) {
                    append(alias.trim())
                }
            }
            fun show() = t
        }
        """,
    ])
    func unstableOuterMemberDoesNotSmartCastInsideReceiverLambda(body: String) throws {
        let ctx = try semaContext(from: body, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    // KUU-4607: the deferred local-function body keeps stable property flow
    // facts from its declaration site instead of starting from an empty state.
    @Test(arguments: [
        "fun g(): String = p",
        "fun g() = p",
        "fun g(): String { return p }",
    ])
    func outerClassValMemberSmartCastsInsideLocalFunction(body: String) throws {
        let ctx = try semaContext(from: """
        class C {
            val p: String? = "ok"
            fun f() {
                if (p != null) {
                    \(body)
                    val s: String = g()
                }
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func topLevelValPropertySmartCastsInsideLocalFunction() throws {
        let ctx = try semaContext(from: """
        val top: String? = "ok"
        fun f() {
            if (top != null) {
                fun g() = top
                val s: String = g()
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        // A mutable member property is not a stable smart-cast reference.
        """
        class C {
            var p: String? = "ok"
            fun f() {
                if (p != null) {
                    fun g() = p
                    val s: String = g()
                }
            }
        }
        """,
        // A custom getter can return a different value per call.
        """
        class C(private val raw: String?) {
            val p: String? get() = raw
            fun f() {
                if (p != null) {
                    fun g() = p
                    val s: String = g()
                }
            }
        }
        """,
    ])
    func unstableOuterMemberDoesNotSmartCastInsideLocalFunction(body: String) throws {
        let ctx = try semaContext(from: body, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    // A delegated local val re-reads through getValue, so its member must not
    // inherit a declaration-site null check inside a local function.
    @Test
    func delegatedLocalValMemberDoesNotSmartCastInsideLocalFunction() throws {
        let ctx = try semaContext(from: """
        class Box(val s: String?)
        fun f() {
            val x by lazy { Box("ok") }
            if (x.s != null) {
                fun g(): String = x.s
                g()
            }
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    // A same-named local function must not hide a later reassignment from the
    // stability analysis that allows member smart casts inside local functions.
    @Test
    func reassignmentAfterSameNamedLocalFunctionDoesNotSmartCastInsideLocalFunction() throws {
        let ctx = try semaContext(from: """
        class Box(val s: String?)
        fun f() {
            var b = Box("ok")
            fun b() {}
            if (b.s != null) {
                fun g(): String = b.s
                g()
                b = Box(null)
            }
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ImplicitReceiverLiteralExtensionTests {
    private let declarations = """
    class Builder {
        fun append(value: Byte): Int = 1
        fun append(value: String): Int = 2
    }
    fun Builder.append(value: UByte): Int = 3
    fun Builder.append(vararg values: Byte): Int = 4
    """

    @Test
    func implicitExtensionsContextualizeLiteralsAndKeepMemberPrecedence() throws {
        let source = declarations + """

        fun Builder.probe(): Int {
            append(103, 104, 105)
            append(0x80U)
            return append(127)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for value in [103, 104, 105] {
            let literal = try #require(firstExprID(in: ast) { _, expr in
                if case let .intLiteral(number, _) = expr { return number == Int64(value) }
                return false
            })
            #expect(sema.bindings.exprType(for: literal) == sema.types.byteType)
        }
        let unsigned = try #require(firstExprID(in: ast) { _, expr in
            if case .uintLiteral(128, _) = expr { return true }
            return false
        })
        #expect(sema.bindings.exprType(for: unsigned) == sema.types.ubyteType)
        let memberCall = try #require(firstExprID(in: ast) { _, expr in
            guard case let .call(_, _, args, _) = expr, args.count == 1 else { return false }
            if case .intLiteral(127, _) = ast.arena.expr(args[0].expr) { return true }
            return false
        })
        let chosen = try #require(sema.bindings.callBinding(for: memberCall)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == ["Builder", "append"])
        #expect(sema.symbols.functionSignature(for: chosen)?.parameterTypes == [sema.types.byteType])
    }

    @Test(arguments: ["append(128, 0)", "append(256U)", "append(signed, 0)", "append(unsigned)"])
    func implicitExtensionsRejectOutOfRangeAndTypedVariables(call: String) throws {
        let source = declarations + """

        fun Builder.probe(signed: Int, unsigned: UInt) { \(call) }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError, "Expected rejected argument: \(call)")
    }

    @Test
    func implicitExtensionCannotAccessPrivateDeclarationInAnotherFile() throws {
        let sources = [
            "package sample; class Builder; private fun Builder.append(value: UByte) {}",
            "package sample; fun Builder.use() { append(128U) }",
        ]
        let ctx = try semaContext(from: sources, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError, "A file-private extension must stay inaccessible")
    }

    @Test
    func implicitExtensionCanAccessPrivateDeclarationInSameFile() throws {
        let source = """
        package sample
        class Builder
        private fun Builder.append(value: UByte) {}
        fun Builder.use() { append(128U) }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

/// KUU-3919: an in-scope package extension on the implicit receiver whose
/// arguments cannot satisfy the call must not hide the next lexical/import
/// tier. `serializer(it)` inside `fun TypeInfo.serializer()` fell through to
/// `KSWIFTK-SEMA-0002` because the zero-parameter `TypeInfo.serializer`
/// extension ended candidate collection before the top-level
/// `serializer(KType)` could be seen. An *applicable* same-name extension
/// keeps Kotlin's extension-tier precedence over the top-level overload.
@Suite
struct ImplicitReceiverInapplicableExtensionScopeTests {
    private func callableSymbol(
        named name: String,
        receiver: Bool,
        in ctx: CompilationContext
    ) throws -> SymbolID {
        let sema = try #require(ctx.sema)
        let all = sema.symbols.lookupAll(fqName: [ctx.interner.intern(name)])
        return try #require(all.first {
            (sema.symbols.functionSignature(for: $0)?.receiverType != nil) == receiver
        })
    }

    @Test
    func inapplicableReceiverExtensionYieldsToTopLevelOverload() throws {
        let source = """
        class KType
        class TypeInfo(val kotlinType: KType)
        fun TypeInfo.serializer() {}
        fun serializer(type: KType): KType = type
        fun TypeInfo.probe(): KType = serializer(kotlinType)
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "serializer", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let topLevel = try callableSymbol(named: "serializer", receiver: false, in: ctx)
        #expect(chosen == topLevel)
    }

    @Test
    func implicitReceiverExtensionTypesUntypedLambdaParameters() throws {
        let source = """
        class Receiver
        fun Receiver.one(block: (String) -> String): String = block("")
        fun one(block: (Int) -> Int): Int = block(0)
        fun Receiver.implicit(): String = one { it }
        fun Receiver.named(): String = one { x -> x }
        fun Receiver.annotated(): Int = one { x: Int -> x }
        fun Receiver.two(first: (String) -> String): String = first("")
        fun two(second: (Int) -> Int): Int = second(0)
        fun Receiver.otherLabel(): Int = two(second = { it })
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func applicableReceiverExtensionKeepsPrecedenceOverTopLevel() throws {
        let source = """
        class KType
        class TypeInfo(val kotlinType: KType)
        fun TypeInfo.serializer(type: KType): KType = type
        fun serializer(type: KType): Int = 0
        fun TypeInfo.select(block: (KType) -> KType): KType = block(kotlinType)
        fun select(block: (Int) -> Int): Int = block(0)
        fun TypeInfo.probe(): KType = serializer(kotlinType)
        fun TypeInfo.probeLambda(): KType = select { it }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "serializer", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let extension_ = try callableSymbol(named: "serializer", receiver: true, in: ctx)
        #expect(chosen == extension_)
        let lambdaCall = try #require(nameRefCallExprID(named: "select", in: ast, interner: ctx.interner))
        let lambdaTarget = try callableSymbol(named: "select", receiver: true, in: ctx)
        #expect(sema.bindings.callBinding(for: lambdaCall)?.chosenCallee == lambdaTarget)
    }

    /// KUU-4271: an unqualified `invoke(element)` inside an extension on a
    /// function type (or a typealias of one, like kotlinx-coroutines'
    /// `OnUndeliveredElement<E> = (E) -> Unit`) is `this.invoke(element)`.
    /// An in-scope `invoke` extension on an unrelated receiver
    /// (`CoroutineDispatcher.invoke` in upstream) must not turn that into
    /// `KSWIFTK-SEMA-0002` — function types expose no nominal members for
    /// the ordinary implicit-receiver recovery paths.
    @Test
    func inapplicableInvokeExtensionYieldsToFunctionTypeReceiverInvoke() throws {
        let source = """
        class Dispatcher
        operator fun <T> Dispatcher.invoke(block: () -> T): T = block()
        typealias OnUndeliveredElement<E> = (E) -> Unit
        fun <E> OnUndeliveredElement<E>.callIt(element: E) {
            invoke(element)
        }
        fun use(handler: OnUndeliveredElement<String>) {
            handler.callIt("x")
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "invoke", in: ast, interner: ctx.interner))
        #expect(sema.bindings.exprType(for: call) == sema.types.unitType)
    }

    /// KUU-4093: inside an extension body, a receiver lambda's own members
    /// must win over a same-named scope extension that only matches an outer
    /// tower entry. `callImplicitReceiverType` was picked from the scope
    /// candidates (the `Recv.indexOf` extension matching the `Recv`
    /// extension receiver), so the lambda body's `Idx.indexOf` member was
    /// checked against `Recv` and rejected with SEMA-0002.
    @Test
    func lambdaReceiverMemberBeatsOuterReceiverScopeExtension() throws {
        let source = """
        class Recv
        class Idx { fun indexOf(s: String): Int = 0 }
        fun <R> withIdx(block: Idx.() -> R): R = Idx().block()
        fun Recv.indexOf(s: String): String = "outer"
        fun Recv.probe(): Int = withIdx { indexOf("x") }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try runToKIR(ctx)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let callees = findAllKIRFunctions(in: module).flatMap(\.body).compactMap { instruction -> SymbolID? in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "indexOf"
            else { return nil }
            return symbol
        }
        let chosen = try #require(callees.first)
        let chosenSymbol = try #require(sema.symbols.symbol(chosen))
        #expect(chosenSymbol.fqName == [ctx.interner.intern("Idx"), ctx.interner.intern("indexOf")])
    }
}
#endif
