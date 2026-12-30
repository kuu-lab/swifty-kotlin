#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct LocalExtensionFunctionTests {
    private func makeIsolatedContext(_ source: String) -> CompilationContext {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let path = directory.appendingPathComponent("input.kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    private func localFunctionSymbol(
        named name: InternedString,
        in ast: ASTModule,
        sema: SemaModule
    ) -> SymbolID? {
        guard let index = ast.arena.exprs.indices.first(where: {
            guard case let .localFunDecl(localName, _, _, _, _, _, _, _, _) = ast.arena.exprs[$0] else {
                return false
            }
            return localName == name
        }) else { return nil }
        return sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(index)))
    }

    @Test
    func genericLocalFunctionAcceptsExplicitTypeArgumentsAndShadowsEnumIntrinsic() throws {
        let ctx = try kirContext(from: """
        enum class Color { RED, GREEN, BLUE }
        fun main() {
            fun <T : Enum<T>> enumValueOf(name: String): String = "LOCAL:$name"
            println(enumValueOf<Color>("BLUE"))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbol = try #require(localFunctionSymbol(
            named: ctx.interner.intern("enumValueOf"),
            in: ast,
            sema: sema
        ))
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        #expect(signature.typeParameterSymbols.count == 1)
        #expect(!sema.symbols.typeParameterUpperBounds(for: signature.typeParameterSymbols[0]).isEmpty)

        let binding = try #require(sema.bindings.callBindings.values.first {
            $0.chosenCallee == symbol
        })
        let colorSymbol = try #require(ctx.symbol("Color"))
        let colorType = sema.types.make(.classType(ClassType(
            classSymbol: colorSymbol,
            args: [],
            nullability: .nonNull
        )))
        #expect(binding.substitutedTypeArguments == [colorType])
    }

    @Test
    func localFunctionParametersRequireExplicitTypes() throws {
        let ctx = try semaContext(from: """
        fun probe() {
            fun foo(x) {
                fun bar(y) {
                    fun baz(z) {}
                }
            }
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0033", atLeast: true)], includeStdlib: false)

        let missingTypeDiagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0033")
        #expect(missingTypeDiagnostics.count == 3, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func anonymousFunctionParametersCanUseTheExpectedFunctionType() throws {
        let ctx = try semaContext(from: """
        fun probe(): (Int) -> Int {
            return fun(value) { return value + 1 }
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func localInterfaceExtensionsResolveInRegularAndSuspendFunctions() throws {
        let ctx = try kirContext(from: """
        interface Src {
            val size: Long
            val buffer: ByteArray
        }
        suspend fun outer(s: Src) {
            fun Src.helper(): Long = size
            suspend fun Src.suspHelper(): Boolean = size > 0
            suspend fun Src.bufferHelper(): Byte {
                fun read(): Byte = buffer[1]
                return read()
            }
            val x = s.helper()
            val y = s.suspHelper()
            val b = s.bufferHelper()
        }
        fun topLevel(s: Src) {
            fun Src.helper2(): Long = size
            val z = s.helper2()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for (name, isSuspend) in [("helper", false), ("suspHelper", true), ("bufferHelper", true), ("helper2", false)] {
            let symbol = try #require(localFunctionSymbol(named: ctx.interner.intern(name), in: ast, sema: sema))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(signature.receiverType != nil)
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == symbol })
            let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == symbol })
            #expect(function.params.contains {
                $0.symbol == SyntheticSymbolScheme.receiverParameterSymbol(for: symbol)
            })
            #expect(signature.isSuspend == isSuspend)
            #expect(function.isSuspend == signature.isSuspend)
        }
        let readSymbol = try #require(localFunctionSymbol(named: ctx.interner.intern("read"), in: ast, sema: sema))
        let read = try #require(findAllKIRFunctions(in: module).first { $0.symbol == readSymbol })
        #expect(read.params.count == 1, "The nested function must capture the extension receiver")
    }

    @Test
    func nestedExtensionAndShadowedParameterDoNotCaptureOuterReceiver() throws {
        let ctx = try kirContext(from: """
        interface Src { val size: Long }
        fun Src.outer(s: Src): Long {
            fun independent(s: Src): Long {
                fun Src.own(): Long = size
                return s.own()
            }
            return independent(s)
        }
        fun Src.shadowed(size: Long): Long {
            fun read(): Long = size
            return read()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let functions = findAllKIRFunctions(in: module)
        let independentSymbol = try #require(localFunctionSymbol(named: ctx.interner.intern("independent"), in: ast, sema: sema))
        let independent = try #require(functions.first { $0.symbol == independentSymbol })
        let signature = try #require(sema.symbols.functionSignature(for: independent.symbol))
        #expect(independent.params.map(\.symbol) == signature.valueParameterSymbols)
        let readSymbol = try #require(localFunctionSymbol(named: ctx.interner.intern("read"), in: ast, sema: sema))
        let read = try #require(functions.first { $0.symbol == readSymbol })
        #expect(read.params.count == 1)
        #expect(read.params.first?.type == sema.types.longType)
    }

    @Test
    func receiverSurvivesParsingAndBindsThis() throws {
        let ctx = try semaContext(from: """
        fun probe(): Int {
            fun Int.twice(): Int = this * 2
            return 3.twice()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let localID = try #require(ast.arena.exprs.indices.first {
            if case .localFunDecl = ast.arena.exprs[$0] { return true }
            return false
        })
        guard case let .localFunDecl(name, receiver, params, _, _, _, _, _, _) = ast.arena.exprs[localID] else {
            Issue.record("Expected local function")
            return
        }
        #expect(name == ctx.interner.intern("twice"))
        #expect(receiver != nil)
        #expect(params.isEmpty)
        let symbol = try #require(sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(localID))))
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        #expect(signature.receiverType == sema.types.intType)
        #expect(signature.parameterTypes.isEmpty)
        let thisID = try #require(ast.arena.exprs.indices.first {
            if case .thisRef = ast.arena.exprs[$0] { return true }
            return false
        })
        #expect(sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(thisID))) ==
            SyntheticSymbolScheme.receiverParameterSymbol(for: symbol))
    }

    @Test(arguments: [
        """
        fun probe(): String {
            fun String.decorate(): String { return this + "!" }
            return "ok".decorate()
        }
        """,
        """
        fun probe(n: Int?): Int {
            fun Int?.orZero(): Int = this ?: 0
            return n.orZero()
        }
        """,
        """
        fun Int.probe(): Int {
            val bonus = 10
            fun Int.combine(extra: Int = 1): Int = this + this@probe + bonus + extra
            return 3.combine()
        }
        """,
        """
        fun probe(): Int {
            fun Int.nested(): Int {
                fun read(): Int = this
                return read()
            }
            return 3.nested()
        }
        """,
        """
        fun probe(): Int {
            fun Int.nested(): Int = with("abc") { this.length + this@nested }
            return 3.nested()
        }
        """,
    ])
    func acceptsLocalExtensionReceivers(source: String) throws {
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func localNullablePrimitiveOperatorWinsInsideImplicitLambda() throws {
        let ctx = try kirContext(
            from: """
        infix operator fun Int?.plus(a: Int): Int = -100
        fun foo(f: (Int?) -> Int): Int = f(0)
        fun box(): Int {
            infix operator fun Int?.plus(a: Int): Int = a!! + 2
            if (foo { it + 1 } != 3) return -1
            if (foo { it plus 1 } != 3) return -2
            return 0
        }
        """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let localPlus = try #require(localFunctionSymbol(
            named: ctx.interner.intern("plus"),
            in: ast,
            sema: sema
        ))
        let localPlusCalls = sema.bindings.callBindings.values.filter { $0.chosenCallee == localPlus }
        #expect(localPlusCalls.count == 2, "Both operator and infix syntax should bind the local plus: \(localPlusCalls)")
    }

    @Test
    func liftedCallPassesCaptureBeforeReceiverAndValueParameters() throws {
        let ctx = try kirContext(from: """
        fun probe(base: Int): Int {
            fun Int.add(extra: Int): Int = base + this + extra
            return 3.add(4)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = KnownCompilerNames(interner: ctx.interner)
        let symbol = try #require(localFunctionSymbol(named: names.add, in: ast, sema: sema))
        let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == symbol })
        #expect(function.params.count == 3)
        #expect(function.params[1].symbol == SyntheticSymbolScheme.receiverParameterSymbol(for: function.symbol))
        #expect(function.params[2].symbol == sema.symbols.functionSignature(for: function.symbol)?.valueParameterSymbols.first)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let arguments = try #require(body.compactMap { instruction -> [KIRExprID]? in
            if case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
               symbol == function.symbol { return arguments }
            return nil
        }.first)
        #expect(arguments.count == 3)
    }

    @Test
    func ordinaryLocalFunctionStillRejectsThisOutsideReceiverScope() throws {
        let ctx = try semaContext(from: "fun probe() { fun invalid(): Int = this }", expecting: [.anySeverity("KSWIFTK-SEMA-0051", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0051" })
    }

    @Test
    func localExtensionIsNotVisibleOutsideItsDeclarationScope() throws {
        let ctx = try semaContext(from: """
        fun declare() {
            fun Int.localOnly(): Int = this
            println(2.localOnly())
        }
        fun probe(): Int = 3.localOnly()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0051" })
    }

    @Test
    func applicableMemberStillShadowsLocalExtension() throws {
        let ctx = try semaContext(from: """
        class Choice { fun select(): Int = 30 }
        fun probe(): Int {
            fun Choice.select(): Int = 99
            return Choice().select()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let localID = try #require(ast.arena.exprs.indices.first {
            if case .localFunDecl = ast.arena.exprs[$0] { return true }
            return false
        })
        let local = try #require(sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(localID))))
        #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == local })
        let choice = try #require(ctx.symbol("Choice"))
        let member = try #require(ctx.symbol("Choice.select"))
        #expect(sema.symbols.parentSymbol(for: member) == choice)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == member })
    }

    @Test
    func localExtensionIsConsideredWhenMemberIsInapplicable() throws {
        let ctx = try kirContext(from: """
        class Choice { fun select(text: String): Int = 40 }
        fun probe(): Int {
            fun Choice.select(n: Int): Int = n + 1
            return Choice().select(2)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let localID = try #require(ast.arena.exprs.indices.first {
            if case .localFunDecl = ast.arena.exprs[$0] { return true }
            return false
        })
        let local = try #require(sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(localID))))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == local })
    }

    @Test
    func contextualLocalFunctionWinsOverSameNamedLocalExtension() throws {
        let ctx = makeIsolatedContext("""
        fun <T, R> with(receiver: T, block: T.() -> R): R = receiver.block()
        class A
        fun probe() {
            fun foo(a: A): Int = 1
            fun A.foo(): Int = 2
            context(a: A) fun foo(): Int = 3
            with(A()) { foo() }
            A().foo()
            foo(A())
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let fooName = ctx.interner.intern("foo")
        let ast = try #require(ctx.ast)
        var fooFunctions: [(symbol: SymbolID, signature: FunctionSignature)] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(id) else { continue }
            guard case let .localFunDecl(name, _, _, _, _, _, _, _, _) = expr,
                  name == fooName,
                  let symbol = sema.bindings.identifierSymbol(for: id),
                  let signature = sema.symbols.functionSignature(for: symbol)
            else { continue }
            fooFunctions.append((symbol, signature))
        }
        let contextFunction = try #require(fooFunctions.first { $0.signature.contextParameterTypes.count == 1 })
        let extensionFunction = try #require(fooFunctions.first { $0.signature.receiverType != nil })
        let valueFunction = try #require(fooFunctions.first {
            $0.signature.contextParameterTypes.isEmpty
                && $0.signature.receiverType == nil
                && $0.signature.parameterTypes.count == 1
        })
        #expect(sema.bindings.callBindings.values.filter {
            $0.chosenCallee == contextFunction.symbol
        }.count == 1)
        #expect(sema.bindings.callBindings.values.filter {
            $0.chosenCallee == extensionFunction.symbol
        }.count == 1)
        #expect(sema.bindings.callBindings.values.filter {
            $0.chosenCallee == valueFunction.symbol
        }.count == 1)
    }

    @Test
    func localExtensionOnClassReceiverInvokesThroughLexicalCallee() throws {
        let ctx = try kirContext(from: """
        class OuterDelegate
        fun ordinaryLocalCall() {
            fun OuterDelegate.read(): Int = 4
            println(OuterDelegate().read())
            OuterDelegate().read()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbol = try #require(localFunctionSymbol(
            named: ctx.interner.intern("read"),
            in: ast,
            sema: sema
        ))
        #expect(sema.bindings.callableTargets.values.contains { $0 == .symbol(symbol) })
    }

    @Test
    func localExtensionInvocationPreservesBareNameRejection() throws {
        let ctx = try semaContext(from: """
        class OuterDelegate
        fun probe() {
            fun OuterDelegate.read(): Int = 4
            val reference = OuterDelegate().read
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0309", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0309" })
    }

    @Test
    func bareLocalExtensionReferenceIsRejectedWithoutThisDiagnostic() throws {
        let ctx = try semaContext(from: """
        fun probe() {
            fun Int.twice(): Int = this * 2
            val reference = ::twice
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0051" })
    }

    @Test(arguments: [
        ("unaryPlus", """
        fun box(): String {
            val sb = StringBuilder()
            operator fun String.unaryPlus() { sb.append(this) }
            +"OK"
            return sb.toString()!!
        }
        fun main() { println(box()) }
        """),
        ("unaryMinus", """
        fun box(): String {
            val sb = StringBuilder()
            operator fun String.unaryMinus() { sb.append(this) }
            -"OK"
            return sb.toString()!!
        }
        fun main() { println(box()) }
        """),
    ])
    func statementPrefixUnaryAfterLocalFunctionDispatchesToLocalOperator(
        operatorName: String,
        source: String
    ) throws {
        // A `+x`/`-x` statement on the line after a block-bodied local
        // function is a new statement, not a continuation of the function
        // body (`f() { } + x` continues only on the same line). The parser used
        // to swallow the newline `+x`/`-x` into the preceding declaration, so
        // no unary expression was built and the local `operator fun` never ran.
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let localSymbol = try #require(localFunctionSymbol(
            named: ctx.interner.intern(operatorName),
            in: ast,
            sema: sema
        ))
        let boundToLocal = sema.bindings.callBindings.contains { exprID, binding in
            guard binding.chosenCallee == localSymbol,
                  case .unaryExpr = ast.arena.expr(exprID)
            else {
                return false
            }
            return true
        }
        #expect(boundToLocal, "The prefix-unary statement must bind to the local \(operatorName) operator")
    }

    @Test
    func localExtensionFunctionOutranksSameNamedCallableLocalOnExplicitReceiver() throws {
        // KUU-3791: a local extension function is a declaration, not a
        // function value. Declared in the same block as a same-named
        // `String.() -> Boolean` local, `"1".foo()` must bind the function —
        // Kotlin prints `true`, while invoking the value prints `false`.
        let ctx = try kirContext(from: """
        fun probe(): Boolean {
            val foo: String.() -> Boolean = { false }
            fun String.foo(): Boolean { return true }
            return "1".foo()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let foo = try #require(localFunctionSymbol(
            named: ctx.interner.intern("foo"),
            in: ast,
            sema: sema
        ))
        let call = try #require(memberCallExprIDs(named: "foo", in: ast, interner: ctx.interner).first)
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee == foo)
    }

    @Test
    func memberExtensionFunctionOutranksCallableMemberPropertyOnExplicitReceiver() throws {
        // KUU-3791: a member extension function and a member `val` of
        // function type sit on the same implicit-receiver tier, where the
        // declaration wins (`B.test3` in the Kotlin `extensionFunInvoke`
        // test prints `true`).
        let ctx = try kirContext(from: """
        class Box {
            val foo: String.() -> Boolean = { false }
            fun String.foo(): Boolean = true
            fun probe(): Boolean = "1".foo()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let memberFoo = try #require(sema.symbols.lookupAll(
            fqName: ["Box", "foo"].map(ctx.interner.intern)
        ).first {
            sema.symbols.symbol($0)?.kind == .function
        })
        let call = try #require(memberCallExprIDs(named: "foo", in: ast, interner: ctx.interner).first)
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee == memberFoo)
    }

    @Test
    func innerLocalExtensionFunctionOutranksOuterCallableLocal() throws {
        // KUU-3791: a local extension function declared inside a deeper
        // lexical level still wins over a `val` in an enclosing scope —
        // `"1".foo()` binds the function, not the outer callable value.
        let ctx = try kirContext(from: """
        fun probe(): Boolean {
            val foo: String.() -> Boolean = { false }
            fun inner(): Boolean {
                fun String.foo(): Boolean = true
                return "1".foo()
            }
            return inner()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let foo = try #require(localFunctionSymbol(
            named: ctx.interner.intern("foo"),
            in: ast,
            sema: sema
        ))
        let call = try #require(memberCallExprIDs(named: "foo", in: ast, interner: ctx.interner).first)
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee == foo)
    }

    @Test
    func innerCallableLocalStillOutranksOuterLocalExtensionFunction() throws {
        // KUU-3791: the nearer scope wins over declarations too — a `val` in
        // a nested body shadows an outer local extension function, so
        // `"1".foo()` keeps invoking the value (`false`) instead of binding
        // the function.
        let ctx = try kirContext(from: """
        fun probe(): Boolean {
            fun String.foo(): Boolean = true
            fun inner(): Boolean {
                val foo: String.() -> Boolean = { false }
                return "1".foo()
            }
            return inner()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let foo = try #require(localFunctionSymbol(
            named: ctx.interner.intern("foo"),
            in: ast,
            sema: sema
        ))
        let call = try #require(memberCallExprIDs(named: "foo", in: ast, interner: ctx.interner).first)
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee != foo)
        let target = try #require(sema.bindings.identifierSymbol(for: call))
        #expect(target != foo)
        #expect(sema.symbols.symbol(target)?.kind == .local)
        #expect(sema.symbols.symbol(target)?.name == ctx.interner.intern("foo"))
    }
}
#endif
