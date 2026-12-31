@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

struct ReceiverLambdaInferenceTests {
    private let declarations = """
        class Payload { fun marker(): Int = 1 }
        class Box<T>(val value: T) {
            fun <R> transform(f: (T) -> R): R = f(value)
        }
        fun <T, R> Box<T>.convert(f: (T) -> R): R = f(value)
        fun <T, R> Box<Box<T>>.convert(f: (T) -> R): R = f(value.value)
        """

    @Test
    func ignoresExtensionWhoseNestedReceiverDoesNotMatch() throws {
        let source = declarations + "\nfun test(box: Box<Payload>) = box.convert { it.marker() }"
        _ = try semaContext(from: source, includeStdlib: false)
    }

    @Test
    func declaredMemberSuppliesLambdaInput() throws {
        let source = declarations + "\nfun test(box: Box<Payload>): Int = box.transform { it.marker() }"
        _ = try semaContext(from: source, includeStdlib: false)
    }

    @Test
    func rejectsIncompatibleLambdaInput() throws {
        let source = declarations + "\nfun test(box: Box<Payload>) = box.convert { value: Int -> value }"
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
    }

    @Test
    func jointlyInfersRepeatedCovariantReceiverArguments() throws {
        let source = """
            open class Base { fun marker(): Int = 1 }
            class Left : Base()
            class Right : Base()
            class Product<out A, out B>(val first: A, val second: B)
            fun <T, R> Product<T, T>.inspectBoth(f: (T) -> R): R = f(first)
            fun test(product: Product<Left, Right>): Int = product.inspectBoth { it.marker() }
            """
        _ = try semaContext(from: source, includeStdlib: false)
    }

    @Test
    func jointlyInfersReceiverAndValueArgument() throws {
        let source = """
            open class Base { fun marker(): Int = 1 }
            class Left : Base()
            class Right : Base()
            class Holder<out T>(val value: T)
            fun <T, R> Holder<T>.inspectWith(other: T, f: (T) -> R): R = f(value)
            fun test(value: Holder<Left>, right: Right): Int = value.inspectWith(right) { it.marker() }
            """
        _ = try semaContext(from: source, includeStdlib: false)
    }

    @Test
    func usesTheSameReceiverBindingInLambdaParametersAndReturn() throws {
        let source = """
            open class Base
            class Left : Base()
            class Right : Base()
            class Product<out A, out B>(val first: A, val second: B)
            fun <T> Product<T, T>.inspectIdentity(f: (T) -> T): T = f(first)
            """
        _ = try semaContext(
            from: source + "\nfun test(product: Product<Left, Right>): Base = product.inspectIdentity { it }",
            includeStdlib: false
        )
        _ = try semaContext(
            from: source + """
                \nfun test(product: Product<Left, Right>): Any = product.inspectIdentity { "unrelated" }
                """,
            expecting: [.error(atLeast: true)],
            includeStdlib: false
        )
    }

    @Test
    func propagatesReceiverTypeArgumentsThroughOrdinaryCalls() throws {
        let source = """
            // Local stand-ins keep this a pure Sema test, independent of the
            // bundled stdlib's synthetic stubs and name-based fallbacks.
            class Payload { fun marker(): Int = 1 }
            class Mapping<K, V>(val entry: Entry<K, V>) {
                class Entry<K, V>(val key: K, val value: V)
            }
            class Flow<out T>(val value: T)
            class Pair<A, B>(val first: A, val second: B)
            fun <Element, R> Iterable<Element>.reviewElements(f: (Element) -> R): R = f(iterator().next())
            fun <K, V, R> Mapping<K, V>.reviewEntries(f: (Mapping.Entry<K, V>) -> R): R = f(entry)
            fun <A, B, R> Flow<Pair<A, B>>.reviewFlow(f: (Pair<A, B>) -> R): R = f(value)
            class Nested<T>(val value: List<T>) {
                fun <R> reviewMembers(f: (List<T>) -> R): R = f(value)
            }
            fun nested(values: List<List<Int>>): Int = values.reviewElements { it[0] + 1 }
            fun nullable(values: List<String?>): Int = values.reviewElements { it?.length ?: 0 }
            fun entries(values: Mapping<String, Payload>): Int =
                values.reviewEntries { it.key.length + it.value.marker() }
            fun flow(values: Flow<Pair<String, Int>>): Int =
                values.reviewFlow { it.first.length + it.second }
            fun member(values: Nested<List<Int>>): Int =
                values.reviewMembers { it[0][0] + 1 }
            """
        let ctx = try semaContext(from: source, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let lambdaIDs = allExprIDs(in: ast, path: ctx.options.inputs[0], ctx: ctx) { _, expr in
            if case .lambdaLiteral = expr { return true }
            return false
        }
        let inputTypes = lambdaIDs.compactMap { id -> TypeID? in
            guard let type = sema.bindings.exprType(for: id),
                  case let .functionType(function) = sema.types.kind(of: type)
            else { return nil }
            return function.params.first
        }
        #expect(inputTypes.count == 5)
        #expect(inputTypes.contains(sema.types.makeNullable(sema.types.stringType)))
    }
}

@Suite
struct ReceiverSAMOverloadRankingTests {
    @Test func distinctDirectAndSamInputsChooseFromLambdaShape() throws {
        _ = try semaContext(from: """
        fun interface TextAction { fun call(value: String): Int }
        open class Base
        class Leaf : Base()
        fun Base.choose(block: (Int) -> Int): String = "direct"
        fun Leaf.choose(block: TextAction): Int = 2
        fun checkImplicit(): String {
            val result = Leaf().choose { 42 }
            return result
        }
        fun checkExplicitDirect(): String {
            val result = Leaf().choose { value: Int -> value }
            return result
        }
        fun checkExplicitSam(): Int {
            val result = Leaf().choose { value: String -> value.length }
            return result
        }
        fun checkTyped(): String {
            val op: (Int) -> Int = { 42 }
            val result = Leaf().choose(op)
            return result
        }
        """)
    }
    @Test func adaptedSamResultMustBeCompatibleToPruneDirectFunction() throws {
        _ = try semaContext(from: """
        fun interface TextAction { fun call(value: Int): String }
        open class Base
        class Leaf : Base()
        fun Base.render(block: (Int) -> Int): String = "direct"
        fun Leaf.render(block: TextAction): Int = 2
        fun Base.format(block: (Int) -> Any): String = "direct"
        fun Leaf.format(block: TextAction): Int = 2
        fun checkIncompatibleReturn(): String {
            val result = Leaf().render { 42 }
            return result
        }
        fun checkCovariantReturn(): Int {
            val result = Leaf().format { "hello" }
            return result
        }
        """)
    }
}

@Suite
struct ReceiverLambdaMemberExtensionTests {
    @Test
    func inapplicableSAMMemberFallsBackToGenericMemberExtension() throws {
        let ctx = makeContextFromSource("""
        fun interface Parser<out T> { fun parse(source: String): T }
        class State {
            fun <T> Parser<T>.parse(): T = parse("")
        }
        fun <T> parser(block: State.() -> T): Parser<T> = Parser { block(State()) }
        fun <T> combine(element: Parser<T>, separator: Parser<Unit>): Parser<T> {
            val wrapped = parser {
                separator.parse()
                element.parse()
            }
            return wrapped
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let extensions = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("parse")
                && sema.symbols.memberExtensionOwnerSymbol(for: $0.chosenCallee) != nil
        }
        #expect(extensions.count == 2)
        #expect(extensions.contains { $0.substitutedTypeArguments.contains(sema.types.unitType) })
    }

    @Test
    func applicableMemberKeepsPrecedenceInsideReceiverLambda() throws {
        let ctx = makeContextFromSource("""
        class Parser { fun parse(source: String): Int = 1 }
        class State { fun Parser.parse(source: String): Int = 2 }
        fun parser(block: State.() -> Int): Int = block(State())
        fun use(p: Parser): Int = parser { p.parse("source") }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let parseCalls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("parse")
        }
        #expect(parseCalls.count == 1)
        #expect(parseCalls.allSatisfy { sema.symbols.memberExtensionOwnerSymbol(for: $0.chosenCallee) == nil })
    }

    @Test
    func memberExtensionNotOperatorResolvesInsideSuspendReceiverLambda() throws {
        let ctx = makeContextFromSource("""
        class Context {
            var res: String = ""
            operator fun Any.not() { res = "OK" }
        }
        fun coVerify(verifyBlock: suspend Context.() -> Unit) {}
        fun use(c: Any) { coVerify { !c } }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let notCalls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("not")
        }
        #expect(notCalls.count == 1)
        let callee = try #require(notCalls.first?.chosenCallee)
        let owner = try #require(sema.symbols.memberExtensionOwnerSymbol(for: callee))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Context"))
    }

    @Test
    func memberExtensionNotOperatorResolvesInsideReceiverLambda() throws {
        let ctx = makeContextFromSource("""
        var res = "FAIL"
        class Context {
            operator fun Any.not() { res = "OK" }
        }
        fun coVerify(block: Context.() -> Unit) { Context().block() }
        fun main() { val c = Any(); coVerify { !c } }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let notCalls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("not")
        }
        #expect(notCalls.count == 1)
        let callee = try #require(notCalls.first?.chosenCallee)
        let owner = try #require(sema.symbols.memberExtensionOwnerSymbol(for: callee))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Context"))
    }

    @Test
    func memberExtensionStillRequiresDispatchReceiver() throws {
        let ctx = makeContextFromSource("""
        fun interface Parser<out T> { fun parse(source: String): T }
        class State { fun <T> Parser<T>.parse(): T = parse("") }
        fun outside(p: Parser<Int>): Int = p.parse()
        """)
        try runSema(ctx)
        // With `State` out of scope the member extension is not callable, so
        // resolution falls to `Parser.parse(source:)` and reports the missing
        // argument — kotlinc's own "no value passed for parameter" diagnostic.
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0480" })
    }

    @Test
    func contextualMemberExtensionResolvesAcrossNestedReceiverLambdas() throws {
        let ctx = try kirContext(from: """
        @file:OptIn(kotlin.ExperimentalContextParameters::class)

        class Context
        class Extended
        class Containing {
            context(_: Context) fun Extended.foo(obj: Any? = null) {}
        }
        fun caller() = with(Containing()) { with(Context()) { Extended().foo() } }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let fooCall = try #require(sema.bindings.callBindings.values.first {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("foo")
        })
        let owner = try #require(sema.symbols.memberExtensionOwnerSymbol(for: fooCall.chosenCallee))
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Containing"))
        #expect(fooCall.contextParameterReceiverSymbols.count == 1)
        #expect(fooCall.contextParameterReceiverSymbols.allSatisfy { $0 != nil })
    }

    @Test
    func memberExtensionGetResolvesInsideAnonymousObjectInReceiverLambda() throws {
        let ctx = makeContextFromSource("""
        fun <T, R> myWith(receiver: T, block: T.() -> R): R = receiver.block()
        object Foo2 { operator fun Any?.get(key: String) = "OK" }
        object Main {
            fun bar() = myWith(Foo2) {
                val x = object { val y = 38["Hello!"] }
                x.y
            }
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let getCalls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("get")
                && sema.symbols.memberExtensionOwnerSymbol(for: $0.chosenCallee) != nil
        }
        #expect(getCalls.count == 1)
        let owner = try #require(getCalls.first.flatMap {
            sema.symbols.memberExtensionOwnerSymbol(for: $0.chosenCallee)
        })
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Foo2"))
    }

    @Test
    func memberExtensionSetResolvesInsideAnonymousObjectInitInReceiverLambda() throws {
        let ctx = makeContextFromSource("""
        var result = "fail"
        fun <T, R> myWith(receiver: T, block: T.() -> R): R = receiver.block()
        object Foo2 {
            operator fun Any?.get(key: String) = "OK"
            operator fun Any?.set(key: String, value: String) { result = value }
        }
        object Main {
            fun bar() = myWith(Foo2) {
                val x = object { init { 38["Hello!"] = "OK" } }
                result
            }
        }
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let setCalls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("set")
                && sema.symbols.memberExtensionOwnerSymbol(for: $0.chosenCallee) != nil
        }
        #expect(setCalls.count == 1)
        let owner = try #require(setCalls.first.flatMap {
            sema.symbols.memberExtensionOwnerSymbol(for: $0.chosenCallee)
        })
        #expect(sema.symbols.symbol(owner)?.name == ctx.interner.intern("Foo2"))
    }
}

#if canImport(Testing)
@Suite
struct ImplicitReceiverMemberScopeFallbackProbeTests {
    private func expectPicksTopLevel(_ source: String, callee: String = "pick", count: Int = 1) throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .call(target, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(target) else { return false }
            return ctx.interner.resolve(name) == callee
        }
        #expect(calls.count == count)
        for call in calls {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(chosen)?.fqName.map { ctx.interner.resolve($0) } == [callee])
            #expect(sema.bindings.implicitReceiverMemberNames[call] == nil)
        }
    }

    @Test(arguments: ["-1", "+1"])
    func signedIntegerLiteralArgumentFallsThroughToTopLevelFunction(argument: String) throws {
        try expectPicksTopLevel("""
        interface S { fun pick(value: Boolean): String }
        fun pick(value: Int): String = "outer"
        fun S.read(): String = pick(\(argument))
        """)
    }

    @Test
    func stringTemplateArgumentFallsThroughToTopLevelFunction() throws {
        try expectPicksTopLevel("""
        interface S { fun pick(value: Boolean): String }
        fun pick(value: String): String = value
        fun S.read(n: Int): String = pick("neg: $n")
        """)
    }

    @Test
    func nameReferenceArgumentFallsThroughToTopLevelFunction() throws {
        try expectPicksTopLevel("""
        interface S { fun pick(value: Boolean): String }
        fun pick(value: Int): String = "outer"
        fun S.read(): String {
            val value = 1
            return pick(value)
        }
        """)
    }

    @Test
    func companionRetypedNameReferenceFallsThroughToTopLevelFunction() throws {
        try expectPicksTopLevel("""
        class Box { companion object }
        interface S { fun pick(value: Box): String }
        fun pick(value: Box.Companion): String = "outer"
        fun S.read(): String = pick(Box)
        """)
    }

    @Test
    func booleanBinaryArgumentFallsThroughToTopLevelFunction() throws {
        try expectPicksTopLevel("""
        interface S { fun pick(value: Int): String }
        fun pick(value: Boolean): String = "outer"
        fun S.read(n: Int): String = pick(n >= 0)
        fun S.readLiteral(): String = pick(true)
        fun S.readName(flag: Boolean): String = pick(flag)
        """, count: 3)
    }
}

@Suite
struct ImplicitItUsageLeanTests {

    @Test
    func explicitNonItNestedLambdaParameterKeepsOuterImplicitItVisible() throws {
        let diagnostics = try processDiagnostics(lambdaBody: "run { x -> it }")
        #expect(
            diagnostics.filter { $0.code == "KSWIFTK-SEMA-0003" }.count == 1,
            "Expected the outer implicit-it ambiguity, got: \(diagnostics)"
        )
    }

    @Test
    func implicitNestedLambdaShadowsOuterImplicitIt() throws {
        let diagnostics = try processDiagnostics(lambdaBody: "run { it }")
        #expect(
            diagnostics.filter { $0.code == "KSWIFTK-SEMA-0003" }.isEmpty,
            "Expected refinement without an outer implicit-it ambiguity, got: \(diagnostics)"
        )
    }

    @Test
    func explicitItNestedLambdaParameterShadowsOuterImplicitIt() throws {
        let diagnostics = try processDiagnostics(lambdaBody: "run { it -> it }")
        #expect(
            diagnostics.filter { $0.code == "KSWIFTK-SEMA-0003" }.isEmpty,
            "Expected the inner explicit `it` to shadow the outer parameter, got: \(diagnostics)"
        )
    }

    private func processDiagnostics(lambdaBody: String) throws -> [Diagnostic] {
        let source = """
        package sample
        fun run(block: (Int) -> Int): Int = block(1)
        fun process(block: (Int) -> String) = block(1)
        fun process(block: (String) -> Int) = block("a")

        val result = process {
            \(lambdaBody)
        }
        """
        var diagnostics: [Diagnostic] = []
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            diagnostics = diagnosticsForPath(path, in: ctx)
        }
        return diagnostics
    }
}
#endif
