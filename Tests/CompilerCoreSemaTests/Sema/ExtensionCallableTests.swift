@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ExtensionCallablePropertyTests {
    @Test
    func applicableNominalGetterWinsOverTheBareGenericReceiver() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KClass
        class Box<T>(val item: T)
        val <T> T.brief: T get() = this
        val <T> Box<T>.brief: T get() = item
        val <T : Any> T.label: String get() = "general"
        val <T> Box<T>.label: String get() = "nominal"
        val <T> T.marker: String get() = "general"
        val <T : Any> KClass<T>.marker: String get() = "class token"
        fun token(value: KClass<String>): String = value.marker
        fun tokenFallback(value: Int): String = value.marker
        fun specific(box: Box<String>): String = box.brief
        fun general(value: Int): Int = value.brief
        fun specificBounded(box: Box<String>): String = box.label
        fun generalBounded(value: Int): String = value.label
        fun bad(box: Box<String>): Box<String> = box.brief
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0469"], "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let types = sema.types
        for name in ["brief", "label", "marker"] {
            let getters = sema.bindings.extensionPropertyGetterCalls.values.compactMap { call -> TypeID? in
                guard let property = sema.symbols.parentSymbol(for: call.chosenCallee),
                      sema.symbols.symbol(property)?.name == ctx.interner.intern(name)
                else { return nil }
                return sema.symbols.extensionPropertyReceiverType(for: property)
            }
            #expect(getters.contains { receiver in
                if case .typeParam = types.kind(of: receiver) { return true }
                return false
            })
            #expect(getters.contains { receiver in
                switch types.kind(of: receiver) {
                case .classType, .kClassType: return true
                default: return false
                }
            })
        }
    }

    @Test
    func interfaceMemberExtensionPropertyResolvesFromImplicitDispatchReceiver() throws {
        let ctx = try kirContext(from: """
        interface I { val Int.x: String }
        class C : I { override val Int.x: String get() = "OK" }
        fun box(): String = with(C()) { 1.x }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let errorCodes = ctx.diagnostics.diagnostics.map(\.code)
        guard errorCodes.isEmpty else {
            Issue.record("Unexpected Sema diagnostics: \(errorCodes)")
            return
        }

        guard let getterCall = sema.bindings.extensionPropertyGetterCalls.values.first(where: { call in
            guard let property = sema.symbols.parentSymbol(for: call.chosenCallee) else { return false }
            return sema.symbols.symbol(property)?.name == ctx.interner.intern("x")
        }) else {
            Issue.record("Expected an extension property getter call binding for x")
            return
        }
        guard let dispatchOwner = sema.symbols.memberExtensionOwnerSymbol(for: getterCall.chosenCallee) else {
            Issue.record("Expected the chosen getter to be a member extension")
            return
        }
        let ownerName = try #require(sema.symbols.symbol(dispatchOwner)?.name)
        #expect(ctx.interner.resolve(ownerName) == "C")
    }

    @Test
    func implicitMemberExtensionPropertyKeepsVisibilityChecks() throws {
        let inside = try kirContext(from: """
        class C {
            private val Int.secret: String get() = "OK"
            fun read(): String = with(this) { 1.secret }
        }
        """, includeStdlib: true)
        let insideErrorCodes = inside.diagnostics.diagnostics.map(\.code)
        guard insideErrorCodes.isEmpty else {
            Issue.record("Private access from the declaring class emitted diagnostics: \(insideErrorCodes)")
            return
        }

        let outside = try semaContext(from: """
        class C { private val Int.secret: String get() = "OK" }
        fun read(): String = with(C()) { 1.secret }
        """, includeStdlib: true)
        let outsideErrorCodes = outside.diagnostics.diagnostics.map(\.code)
        #expect(outsideErrorCodes.contains("KSWIFTK-SEMA-0040"), "Expected an inaccessible member-property diagnostic, got \(outsideErrorCodes)")
    }

    /// KUU-3776: an explicitly imported member extension property stays a
    /// `recv.name` candidate even when an unrelated member of the enclosing
    /// class shares its name — the member shadows only unqualified access.
    @Test
    func importedMemberExtensionPropertySurvivesSameNamedClassMember() throws {
        let ctx = try kirContext(from: """
        import Box.Companion.foo
        class Box { companion object { val Long.foo: String get() = "ext" } }
        class T(val foo: Int) {
            fun bar(x: Long) = x.foo
            fun baz() = foo
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let getterCall = try #require(sema.bindings.extensionPropertyGetterCalls.values.first(where: { call in
            guard let property = sema.symbols.parentSymbol(for: call.chosenCallee) else { return false }
            return sema.symbols.symbol(property)?.name == ctx.interner.intern("foo")
        }), "Expected an extension property getter call binding for foo")
        let dispatchOwner = try #require(sema.symbols.memberExtensionOwnerSymbol(for: getterCall.chosenCallee))
        let ownerName = try #require(sema.symbols.symbol(dispatchOwner)?.name)
        #expect(ctx.interner.resolve(ownerName) == "Companion")
    }

    @Test
    func memberPropertiesKeepDispatchAndExtensionReceiversSeparate() throws {
        let ctx = try kirContext(from: """
        class D(private val convertTo: Int.() -> String, private val convert: String.() -> Int) {
            fun f(i: Int): String = i.convertTo()
            fun g(s: String): Int = s.convert()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let bindings = sema.bindings.callableValueCalls.compactMap { exprID, binding in
            isUserSourceExpr(exprID, in: ctx) && binding.extensionCallableExpr != nil ? binding : nil
        }
        #expect(bindings.count == 2)
        for binding in bindings {
            let calleeExpr = try #require(binding.extensionCallableExpr)
            guard case .nameRef = ast.arena.expr(calleeExpr) else {
                Issue.record("Expected a lexical property read, not a read on Int/String")
                continue
            }
            let symbol = try #require(sema.bindings.identifierSymbol(for: calleeExpr))
            #expect(sema.symbols.symbol(symbol)?.kind == .property)
        }
        let module = try #require(ctx.kir)
        for name in ["f", "g"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            #expect(!callees.contains("convertTo"))
            #expect(!callees.contains("convert"))
        }
    }

    @Test
    func genericMemberPropertyInsideMapIsAccepted() throws {
        let ctx = try kirContext(from: """
        class Converter<From, To>(private val convert: From.() -> To) {
            fun one(element: From): To = element.convert()
            fun all(elements: List<From>): List<To> = elements.map { it.convert() }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func stringLengthPropertyCannotBeInvoked() throws {
        let propertyRead = try semaContext(from: """
        fun readLength(): Int = "x".length
        """, includeStdlib: true)
        #expect(!propertyRead.diagnostics.hasError, "Property access should remain valid: \(propertyRead.diagnostics.diagnostics)")

        let propertyCall = try semaContext(from: """
        fun callLength(): Int = "x".length()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(propertyCall.diagnostics.hasError, "A non-callable Int property must not be accepted as a function call")
    }

    @Test
    func moreSpecificExtensionPropertyReceiverWinsBeforeInvokeResolution() throws {
        let ctx = try kirContext(from: """
        open class A { fun invoke(f: A.() -> Unit) = 1 }
        class B { operator fun invoke(f: B.() -> Unit) = 2 }
        open class C
        val C.attr: A get() = A()
        open class D : C()
        val D.attr: B get() = B()
        fun use(): Int = D().attr {}
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "The D.attr overload should be selected: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let getterCall = try #require(sema.bindings.extensionPropertyGetterCalls.values.first { call in
            guard let property = sema.symbols.parentSymbol(for: call.chosenCallee) else { return false }
            return sema.symbols.symbol(property)?.name == ctx.interner.intern("attr")
        })
        let property = try #require(sema.symbols.parentSymbol(for: getterCall.chosenCallee))
        let receiverType = try #require(sema.symbols.extensionPropertyReceiverType(for: property))
        guard case let .classType(receiver) = sema.types.kind(of: receiverType) else {
            Issue.record("Expected D.attr's extension receiver to be nominal")
            return
        }
        let receiverName = try #require(sema.symbols.symbol(receiver.classSymbol)?.name)
        #expect(ctx.interner.resolve(receiverName) == "D")
    }

    @Test
    func memberExtensionWithSameNameAsGenericPropertyIsAccepted() throws {
        let ctx = try kirContext(from: """
        class Converter<From, To>(private val convert: To.() -> From) {
            fun Collection<To>.convert(): List<From> = map { it.convert() }
            fun all(elements: Collection<To>): List<From> = elements.convert()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let memberExtensionCalls = sema.bindings.callBindings.filter { exprID, binding in
            isUserSourceExpr(exprID, in: ctx)
                && sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) } == "convert"
        }
        #expect(memberExtensionCalls.count == 1)
    }

    @Test
    func genericMemberExtensionDoesNotConstrainItsReceiverToTheOwner() throws {
        let ctx = try kirContext(from: """
        class Reader<T> {
            fun String.echo(value: T): T = value
            fun read(text: String, value: T): T = text.echo(value)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func receiverLambdaPropertyInitializerMaterializesCaptures() throws {
        let ctx = try kirContext(from: """
        class Owner(private val offset: Int) {
            private val action: Int.(Int) -> Int = { n -> this + n + offset }
            fun use(i: Int): Int = i.action(3)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        _ = try findKIRFunctionBody(named: "Owner", in: module, interner: ctx.interner)
    }

    @Test(arguments: [
        ("Int", "2"),
        ("Owner<T>", "this"),
        ("Collection<T>", "listOf(value)")
    ])
    func genericMemberExtensionUsesExtensionReceiverConstraints(receiver: String, expression: String) throws {
        let ctx = try kirContext(from: """
        class Owner<T>(private val value: T) {
            fun \(receiver).read(): T = value
            fun run(): T = \(expression).read()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func localParameterAndNullableReceiverFunctionValuesAreAccepted() throws {
        let ctx = try kirContext(from: """
        fun local(i: Int, action: Int.(Int) -> Int): Int = i.action(2)
        fun localTwoParams(i: Int, action: Int.(Int, Int) -> Int): Int = i.action(2, 3)
        fun nullable(s: String?, action: String?.() -> Int): Int = s.action()
        fun safe(s: String?, action: String.() -> Int): Int? = s?.action()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func bareReceiverFunctionCallsUseImplicitReceiverScope() throws {
        let ctx = try kirContext(from: """
        fun scoped(action: Int.(Int) -> Int): Int = with(1) { action(2) }
        fun nested(action: Int.(Int) -> Int): Int = with(1) { with("s") { action(2) } }
        fun Int.extensionReceiver(action: Int.(Int) -> Int): Int = action(1)
        class Owner {
            fun memberThis(action: Owner.(Int) -> Int): Int = action(1)
            fun Int.memberExtension(action: Owner.(Int) -> Int): Int = action(1)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun bad(action: Int.() -> Int): Int = \"x\".action()",
        "fun bad(action: Int.(Int) -> Int): Int = 1.action()",
        "fun bad(action: Int.(Int, Int) -> Int): Int = 1.action(2)",
        "fun bad(action: Int.() -> Int): Int = 1.action(2)",
        "fun bad(action: Int.(Int) -> Int): Int = 1.action(\"x\")",
        "fun bad(action: (Int.() -> Int)?): Int = 1.action()",
        "fun bad(s: String?, action: String.() -> Int): Int = s.action()",
        "fun bad(action: Int.(Int) -> Int): Int = 1.action(value = 2)",
        "fun bad(action: Int.() -> Int): Int = 1.action<Int>()",
        // A bare `f(...)` call must draw the receiver from an implicit
        // receiver scope; without one it is an arity error like kotlinc's
        // "no value passed for parameter" (KUU-3878).
        "fun bad(action: Int.(Int) -> Int): Int = action(1)",
        "fun bad(action: Int.(Int) -> Int): Int = with(\"x\") { action(2) }",
        "fun bad(f: Int.(Int) -> Int): Int = f.invoke(4)",
        "context(i: Int) fun bad(action: Int.(Int) -> Int): Int = action(1)"
    ])
    func invalidReceiverFunctionValueCallsAreRejected(_ source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Invalid receiver-function invocation was accepted: \(source)")
    }
}

@Suite
struct ExtensionLambdaApplicabilityTests {
    @Test
    func genericIterableOnEachTrailingLambdaUsesReceiverElementType() throws {
        try withTemporaryFile(contents: """
        package fixture
        class Outcome<V, E>(val value: V, val error: E?)

        fun <V, E> Iterable<Outcome<V, E>>.simpleEach(
            action: (Outcome<V, E>) -> Unit
        ): Iterable<Outcome<V, E>> = onEach { item -> action(item) }

        fun <V, E> iterableOnEach(
            values: Iterable<Outcome<V, E>>,
            action: (Outcome<V, E>) -> Unit
        ): Iterable<Outcome<V, E>> {
            values.onEach { item: Outcome<V, E> -> action(item) }
            values.onEach(action)
            values.forEach(action)
            return values
        }

        fun <V, E> iterableOnEachIndexed(
            values: Iterable<Outcome<V, E>>
        ): Iterable<Outcome<V, E>> = values.onEachIndexed { index, item ->
            val value: V = item.value
            val error: E? = item.error
            print(index)
        }

        fun listOnEach(
            values: List<Outcome<Int, String>>
        ): List<Outcome<Int, String>> = values.onEach { item -> print(item.value) }

        fun stringOnEach(value: String): String = value.onEach { char: Char -> print(char) }
        """) { path in
            let ctx = try context(inputs: [path])
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: [true, false])
    func iterableAggregateSurvivesInapplicableListOverload(includeListOverload: Bool) throws {
        let source = """
        package fixture
        fun <S, T : S> Iterable<T>.aggregate(operation: (S, T) -> S): S = iterator().next()
        \(includeListOverload ? "fun List<Int>.aggregate(marker: String): String = marker" : "")
        fun result(values: List<Int>): Int =
            values.aggregate<Int, Int> { acc, item -> acc + item }
        """
        try assertAccepted([source], receiver: "Iterable")
    }

    @Test(arguments: [
        "fun List<Int>.aggregate(marker: String): String = marker",
        "fun <S, T : S> List<T>.aggregate(operation: (S) -> S): S = operation(iterator().next())",
        "fun <U> List<Int>.aggregate(operation: (Int, Int) -> Int): Int = operation(9, 9)",
    ])
    func lambdaShapeAndTypeArgumentArityPrecedeSpecificity(overload: String) throws {
        try assertAccepted(["""
        package fixture
        fun <S, T : S> Iterable<T>.aggregate(operation: (S, T) -> S): S = iterator().next()
        \(overload)
        fun result(values: List<Int>): Int = values.aggregate<Int, Int> { acc, item -> acc + item }
        """], receiver: "Iterable")
    }

    @Test
    func inferredAndNamedLambdasSurviveNonCallableOverload() throws {
        // Dependent accumulator inference without explicit types is KUU-2155.
        try assertAccepted(["""
        package fixture
        fun Iterable<Int>.aggregate(operation: (Int, Int) -> Int): Int = operation(iterator().next(), 0)
        fun List<Int>.aggregate(marker: String): String = marker
        fun result(values: List<Int>): Int = values.aggregate { acc, item -> acc + item }
        fun named(values: List<Int>): Int = values.aggregate(operation = { acc, item -> acc + item })
        """], receiver: "Iterable")
    }

    @Test
    func applicableListOverloadRetainsSpecificity() throws {
        try assertAccepted(["""
        package fixture
        fun Iterable<Int>.aggregate(operation: (Int, Int) -> Int): Int = operation(1, 2)
        fun List<Int>.aggregate(operation: (Int, Int) -> Int): Int = operation(3, 4)
        fun result(values: List<Int>): Int = values.aggregate { acc, item -> acc + item }
        """], receiver: "List")
    }

    @Test(arguments: [true, false])
    func nearerScopeFallsBackOnlyWhenInapplicable(applicable: Bool) throws {
        try assertAccepted(["""
        package fixture
        fun <S, T : S> List<T>.aggregate(operation: (S, T) -> S): S = iterator().next()
        fun result(values: List<Int>): Int {
            \(applicable
                ? "fun <S, T : S> Iterable<T>.aggregate(operation: (S, T) -> S): S = iterator().next()"
                : "fun List<Int>.aggregate(marker: String): String = marker")
            return values.aggregate<Int, Int> { acc, item -> acc + item }
        }
        """], receiver: applicable ? "Iterable" : "List")
    }

    @Test
    func inapplicableLocalFunctionOverloadDoesNotHideOuterExtension() throws {
        try assertAccepted(["""
        package fixture
        fun <S, T : S> Iterable<T>.aggregate(operation: (S, T) -> S): S = iterator().next()
        fun result(values: List<Int>): Int {
            fun List<Int>.aggregate(marker: String): String = marker
            return values.aggregate<Int, Int> { acc, item -> acc + item }
        }
        """], receiver: "Iterable")
    }

    @Test
    func inaccessibleOverloadDoesNotHideVisibleExtension() throws {
        try assertAccepted(["""
        package fixture
        private fun List<Int>.aggregate(operation: (Int, Int) -> Int): Int = operation(9, 9)
        """, """
        package fixture
        fun Iterable<Int>.aggregate(operation: (Int, Int) -> Int): Int = operation(1, 2)
        fun result(values: List<Int>): Int = values.aggregate { acc, item -> acc + item }
        """], receiver: "Iterable")
    }

    @Test(arguments: ["private ", ""])
    func fallbackDoesNotAdmitInvisibleOrUnimportedExtensions(visibility: String) throws {
        try withTemporaryFiles(contents: ["""
        package other
        \(visibility)fun <S, T : S> Iterable<T>.aggregate(operation: (S, T) -> S): S = iterator().next()
        """, """
        package fixture
        fun List<Int>.aggregate(marker: String): String = marker
        fun result(values: List<Int>): Int = values.aggregate<Int, Int> { acc, item -> acc + item }
        """]) { paths in
            let ctx = try context(inputs: paths)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError)
        }
    }

    @Test(arguments: [
        "values.aggregate<Int> { acc, item -> acc + item }",
        "values.aggregate<Int, Int, Int> { acc, item -> acc + item }",
        "values.aggregate<Int, Int> { acc, item -> true }",
    ])
    func invalidTypeArgumentsAndLambdaReturnRemainRejected(expression: String) throws {
        try withTemporaryFile(contents: """
        package fixture
        fun <S, T : S> Iterable<T>.aggregate(operation: (S, T) -> S): S = iterator().next()
        fun List<Int>.aggregate(marker: String): String = marker
        fun result(values: List<Int>): Int = \(expression)
        """) { path in
            let ctx = try context(inputs: [path])
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError)
        }
    }

    private func assertAccepted(_ sources: [String], receiver: String) throws {
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = try context(inputs: paths)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let calls = sema.bindings.callBindings.values.filter {
                sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("aggregate")
            }
            #expect(!calls.isEmpty)
            for call in calls {
                let type = try #require(sema.symbols.functionSignature(for: call.chosenCallee)?.receiverType)
                guard case let .classType(nominal) = sema.types.kind(of: type) else {
                    Issue.record("Expected nominal extension receiver")
                    continue
                }
                #expect(sema.symbols.symbol(nominal.classSymbol)?.name == ctx.interner.intern(receiver))
            }
        }
    }

    private func context(inputs: [String]) throws -> CompilationContext {
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        return makeCompilationContext(inputs: inputs, includeStdlib: false, stdlibLibraryPath: artifact)
    }
}
