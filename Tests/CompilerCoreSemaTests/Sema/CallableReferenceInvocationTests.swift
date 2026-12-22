@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct CallableReferenceContextualInputTests {
    @Test(arguments: [false, true])
    func receiverAndKnownArgumentsSelectOverloads(stmtFirst: Bool) throws {
        let exprOverload = "private fun resolve(expr: Expr) {}"
        let stmtOverload = "private fun resolve(stmt: Stmt) {}"
        _ = try SemaFixture(surface: "receiver-specialized overloaded references", includeStdlib: true).make(source: """
        class Expr
        class Stmt
        class Branch(val elseBranch: Stmt?)
        class Variable(val initializer: Expr?)
        class Resolver {
            \(stmtFirst ? stmtOverload : exprOverload)
            \(stmtFirst ? exprOverload : stmtOverload)
            private fun resolve(stmts: List<Stmt>) {}
            fun run(expr: Expr?, stmt: Stmt?, stmts: List<Stmt>?) {
                expr?.let(::resolve)
                stmt?.let(::resolve)
                stmts?.let(::resolve)
                expr?.let { resolve(it) }
                stmt?.let { resolve(it) }
            }
            fun branch(stmt: Branch) { stmt.elseBranch?.let(::resolve) }
            fun variable(stmt: Variable) { stmt.initializer?.let(::resolve) }
        }
        fun describe(expr: Expr): String = "expr"
        fun describe(stmt: Stmt): String = "stmt"
        fun <T, R> consume(value: T, block: (T) -> R): R = block(value)
        fun <T, R> named(block: (T) -> R, value: T): R = block(value)
        fun check(stmt: Stmt?): String? = stmt?.let(::describe)
        fun checkArgument(): String = consume(Stmt(), ::describe)
        fun checkReordered(): String = consume(block = ::describe, value = Stmt())
        fun checkNamed(): String = named(block = ::describe, value = Stmt())
        fun unique(stmt: Stmt) {}
        fun <T> unknown(block: (T) -> Unit) {}
        fun checkUnique() { unknown(::unique) }
        """)
    }

    @Test func originalReturnTypeConstraintsRemainPreferred() throws {
        _ = try SemaFixture(surface: "rigid and structured reference outputs", includeStdlib: true).make(source: """
        class Box<T>(val value: T) {
            fun select(x: Int): Int = x
            fun select(x: Any): T = value
            fun check(): (Int) -> T = ::select
            fun nestedSelect(x: Int): Int = x
            fun nestedSelect(x: Any): List<T> = listOf(value)
            fun nestedCheck(): (Int) -> List<T> = ::nestedSelect
        }
        """)
    }

    @Test func nullableReceiverWithoutSafeCallKeepsNullableInput() throws {
        _ = try SemaFixture(surface: "nullable direct let input", includeStdlib: true).make(source: """
        class Expr
        class Stmt
        fun resolve(expr: Expr?): String = "expr"
        fun resolve(stmt: Stmt): String = "stmt"
        fun check(expr: Expr?): String = expr.let(::resolve)
        """)
    }

    @Test(arguments: [
        "fun check(value: Boolean?) { value?.let(::resolve) }",
        "fun check(value: Expr?) { value.let(::resolve) }",
        "fun check(value: Expr?) { value?.let(::wrongArity) }",
        "fun check() { unknown(::resolve) }",
    ])
    func incompatibleOrUnresolvedInputsAreRejected(use: String) throws {
        let ctx = try semaContext(from: """
        class Expr
        class Stmt
        fun resolve(expr: Expr) {}
        fun resolve(stmt: Stmt) {}
        fun wrongArity(expr: Expr, stmt: Stmt) {}
        fun <T> unknown(block: (T) -> Unit) {}
        \(use)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Invalid reference must be rejected: \(use)")
    }

    @Test func reduceSelectsPrimitiveOperatorReferenceFromElementType() throws {
        let ctx = try semaContext(from: """
        fun listProduct(values: List<Long>): Long = values.reduce(Long::times)
        fun iterableProduct(values: Iterable<Long>): Long = values.reduce(Long::times)
        fun listSum(values: List<Long>): Long = values.reduce(Long::plus)
        fun explicitIterableProduct(values: Iterable<Long>): Long = values.reduce<Long, Long>(Long::times)
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let operations = ast.arena.exprs.indices.compactMap { index -> BinaryOp? in
            let id = ExprID(rawValue: Int32(index))
            guard case .callableRef = ast.arena.expr(id) else { return nil }
            return sema.bindings.primitiveOperatorCallableRef(for: id)
        }
        #expect(operations == [.multiply, .multiply, .add, .multiply])
    }

    @Test func reduceRejectsPrimitiveOperatorReferenceForWrongElementType() throws {
        let ctx = try semaContext(from: """
        fun invalid(values: List<Int>): Int = values.reduce(Long::times)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)

        #expect(ctx.diagnostics.hasError, "A Long operator must not satisfy an Int reducer.")
    }

    @Test func contextualPropertyReferenceIsRejected() throws {
        let ctx = try semaContext(from: """
        @file:OptIn(kotlin.ExperimentalContextParameters::class)

        class A(val tag: String) {
            context(c: String)
            val prop: String get() = tag + c
            val y by A::prop
        }

        class B(val tag: String) {
            val prop: String get() = tag
            val y by B::prop
        }
        """, expecting: [.anySeverity("KSWIFTK-TYPE-0001", atLeast: true)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "Expected one contextual property-reference diagnostic: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-TYPE-0001")
        #expect(errors.first?.message == "Callable references to properties with context parameters are not supported.")
    }

    @Test func unboundReferencesMatchContextParameterExpectedType() throws {
        let ctx = try semaContext(from: """
        class A { fun instance() = true; val p = true }
        fun A.ext() = true
        val A.extp: Boolean get() = true
        fun take(f: context(A) () -> Boolean) { }
        fun callContext(f: context(A) () -> Boolean, receiver: A) = f(receiver)
        fun main() {
            val a = A()
            take(A::instance)
            take(A::ext)
            take(A::p)
            take(A::extp)
            callContext(A::instance, a)
            callContext(A::ext, a)
            callContext(A::p, a)
            callContext(A::extp, a)
        }
        """, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(
            errors.isEmpty,
            "Unbound references must satisfy a context-parameter expected type like kotlinc: \(errors)"
        )
    }

    @Test(arguments: [
        "take(a::instance)",
        "take(a::ext)",
        "take(a::p)",
        "take(a::extp)",
    ])
    func boundReferencesAreRejectedForContextParameterExpectedType(use: String) throws {
        let ctx = try semaContext(from: """
        class A { fun instance() = true; val p = true }
        fun A.ext() = true
        val A.extp: Boolean get() = true
        fun take(f: context(A) () -> Boolean) { }
        fun main() {
            val a = A()
            \(use)
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)

        #expect(
            ctx.diagnostics.hasError,
            "`\(use)` must be rejected for a context-parameter expected type like kotlinc"
        )
    }

    @Test func unrelatedContextParameterTypeIsRejected() throws {
        let ctx = try semaContext(from: """
        class A { fun instance() = true }
        fun takeAny(f: context(Any) () -> Boolean) { }
        fun main() {
            takeAny(A::instance)
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)

        #expect(
            ctx.diagnostics.hasError,
            "`A::instance` must not satisfy `context(Any) () -> Boolean` like kotlinc"
        )
    }

    /// `::topCtx` keeps its `context(A) () -> Boolean` type even inside
    /// `with(a)` — ambient receivers never force reference-site binding.
    /// It therefore satisfies `take(f: context(A) () -> Boolean)` directly
    /// (invocation supplies the context; verified end-to-end the ambient `a`
    /// is not captured). kotlinc rejects both uses because its context
    /// references always bind at the reference site; KSwiftK deliberately
    /// accepts the contextual spelling per KUU-3355/KUU-3770 semantics.
    /// `takePlain(f: (A) -> Boolean)` still rejects: `topCtx`'s `A` is a
    /// context parameter, not a value parameter, so no `(A) -> Boolean`
    /// adaptation exists.
    @Test func contextFunctionReferenceMatchesContextualButNotPlainSpelling() throws {
        let ctx = try semaContext(from: """
        class A { fun instance() = true }
        context(a: A) fun topCtx() = true
        fun take(f: context(A) () -> Boolean) { }
        fun takePlain(f: (A) -> Boolean) { }
        fun main() {
            val a = A()
            with(a) {
                take(::topCtx)
                takePlain(::topCtx)
            }
        }
        """, expecting: [.anySeverity("KSWIFTK-TYPE-0001", atLeast: true)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "Only the `(A) -> Boolean` use must be rejected: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-TYPE-0001")
    }

    /// A callable reference to a context-parameter function keeps its
    /// `context(X) (...) -> R` type and satisfies a `context(X) (...) -> T`
    /// expected type directly — through a generic `T` return, a concrete
    /// return, and with value parameters following the context slots.
    /// (kotlinc 2.4.20 rejects these adaptations; KSwiftK accepts them per
    /// KUU-3355 semantics — regression coverage for the TYPE-0001 rejection
    /// that returned between 04d99b7c33 and 34adf47f8b.)
    @Test func contextFunctionReferencesMatchContextualExpectedType() throws {
        let ctx = try semaContext(from: """
        context(c: String) fun ctxLen(): Int = c.length
        class Foo { val x = "OK" }
        context(f: Foo) fun readX(): String = f.x
        context(c: String) fun greet(name: String): String = "$c:$name"
        fun <T> withCtx(v: String, f: context(String) () -> T): T = with(v) { f() }
        fun <T> withFoo(f: Foo, b: context(Foo) () -> T): T = with(f) { b() }
        fun directCtx(v: String, f: context(String) () -> Int): Int = with(v) { f() }
        fun applyCtx(v: String, f: context(String) (String) -> String): String = with(v) { f("N") }
        fun main() {
            println(withCtx("hi", ::ctxLen))
            println(withFoo(Foo(), ::readX))
            println(directCtx("hey", ::ctxLen))
            println(applyCtx("hi", ::greet))
        }
        """, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(
            errors.isEmpty,
            "Context function references must satisfy contextual expected types: \(errors)"
        )
    }

    @Test func sameTypedContextAnonymousFunctionMatchesContextualType() throws {
        let ctx = try semaContext(from: """
        interface S { fun foo(c: Int) }
        fun main() {
            val f: context(S, S) () -> Unit = context(s1: S, s2: S) fun() { s1.foo(2); s2.foo(3) }
        }
        """, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(
            errors.isEmpty,
            "A same-typed multi-context anonymous function must satisfy `context(S, S) () -> Unit`: \(errors)"
        )
    }

    @Test func compositeGenericResultKeepsPackedVarargReferenceInput() throws {
        let ctx = try semaContext(from: """
        fun <T> make(f: (T) -> Int): (T) -> Int = f
        fun <E> countG(vararg xs: E): Int = xs.size
        fun main() {
            val g: (Array<String>) -> Int = make(::countG)
        }
        """, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "The adapted reference must type-check: \(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let reference = try #require(firstExprID(in: ast) { _, expr in
            if case let .callableRef(_, member, _) = expr {
                return ctx.interner.resolve(member) == "countG"
            }
            return false
        })
        let referenceType = try #require(sema.bindings.exprType(for: reference))
        guard case let .functionType(functionType) = sema.types.kind(of: referenceType) else {
            Issue.record("Expected ::countG to keep a function type.")
            return
        }
        #expect(functionType.params.count == 1)
        guard let parameter = functionType.params.first,
              case let .classType(arrayType) = sema.types.kind(of: sema.types.makeNonNullable(parameter))
        else {
            Issue.record("Expected the packed vararg input Array<String>, got \(functionType.params).")
            return
        }
        #expect(
            sema.symbols.symbol(arrayType.classSymbol)?.fqName
                == ["kotlin", "Array"].map(ctx.interner.intern)
        )
        let binding = try #require(sema.bindings.callableReferenceBinding(for: reference))
        #expect(!binding.isCallableReferenceAdapter)
    }
}

@Suite
struct CallableReferenceVarargMemberTests {
    @Test func reflectiveCallUsesDeclaredVarargAndOrdinaryExtensionTier() throws {
        let ctx = try semaContext(from: """
        package sample

        fun (() -> Int).call(label: String): String = "extension:" + label
        fun value(): Int = 7
        fun arg(value: Int): Int = value
        fun check(flag: () -> Int) {
            val noArgs: Int = (::value).call()
            val positional: Int = (::arg).call(7)
            val spread: Int = (::arg).call(*arrayOf(7))
            val named: Int = (::arg).call(args = arrayOf(7))
            val lexical: String = flag.call(label = "lambda")
            val reference: String = (::value).call(label = "reference")
        }
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let memberName = ["kotlin", "reflect", "KCallable", "call"].map(ctx.interner.intern)
        let extensionName = ["sample", "call"].map(ctx.interner.intern)
        var memberCalls = 0
        var extensionCalls = 0
        var namedCalls = 0
        for (id, binding) in sema.bindings.callBindings {
            guard let declaration = sema.symbols.symbol(binding.chosenCallee),
                  declaration.fqName == memberName || declaration.fqName == extensionName,
                  case let .memberCall(_, _, _, args, _)? = ast.arena.expr(id)
            else { continue }
            if declaration.fqName == memberName {
                memberCalls += 1
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                if args.first?.label == ctx.interner.intern("args") {
                    namedCalls += 1
                    #expect(binding.parameterMapping == [0: 0])
                    #expect(signature.valueParameterIsVararg == [true])
                    #expect(args.first?.isSpread == false)
                }
            } else {
                extensionCalls += 1
            }
        }
        #expect(memberCalls == 4)
        #expect(namedCalls == 1)
        #expect(extensionCalls == 2)
    }

    @Test func rawReflectiveCallRejectsUnsupportedTypeArgumentsAndLabels() throws {
        let ctx = makeContextFromSource("""
        fun target(): Int = 7
        fun check() {
            (::target).call<String>()
            (::target).call(wrong = 7)
        }
        """, includeStdlib: true)
        try runSema(ctx)
        let lines = Set(ctx.errorDiagnostics.compactMap { diagnostic in
            diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        })
        #expect(lines == [3, 4])
    }
}

@Suite
struct CallableReferenceMetadataPropertyTests {
    @Test func rawReferenceMetadataPropertyIsNotAFunction() throws {
        _ = try semaContext(from: """
        fun target(): Int = 7
        fun wrong(): String = (::target).name()
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: true)
    }

    @Test func reflectionPropertiesWinOnlyOnCallableReferenceReceivers() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlin.reflect.KType

        val (() -> Int).name: String get() = "extension-name"
        val (() -> Int).returnType: String get() = "extension-type"
        val (() -> Int).isSuspend: String get() = "extension-suspend"
        val (() -> Int).parameters: String get() = "extension-parameters"

        fun target(): Int = 7
        suspend fun suspended(): Int = 9

        fun metadata() {
            val ref = ::target
            val name: String = ref.name
            val type: KType = ref.returnType
            val suspendedFlag: Boolean = (::suspended).isSuspend
            val parameterCount: Int = ref.parameters.size
        }

        fun extensions(value: () -> Int) {
            val name: String = value.name
            val type: String = value.returnType
            val suspendedFlag: String = value.isSuspend
            val parameters: String = value.parameters
        }
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let selected = Set(sema.bindings.identifierSymbols.values.compactMap { symbol in
            sema.symbols.symbol(symbol).map { $0.fqName.map(ctx.interner.resolve).joined(separator: ".") }
        })
        for property in ["name", "returnType", "isSuspend", "parameters"] {
            #expect(selected.contains("kotlin.reflect.KCallable." + property))
            let extensionProperty = try #require(sema.symbols.lookup(fqName: ["sample", property].map(ctx.interner.intern)))
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: extensionProperty))
            #expect(sema.bindings.extensionPropertyGetterCalls.values.contains { $0.chosenCallee == getter })
        }
    }
}

@Suite
struct CallableReferenceCallByContextTests {
    @Test func callableReferenceCallByRejectsExplicitFunctionTypeArguments() throws {
        _ = try semaContext(from: """
        fun target(): Int = 7
        fun check() { (::target).callBy<String>(emptyMap()) }
        """, expecting: [.error("KSWIFTK-SEMA-0002")], includeStdlib: true)
    }

    @Test func inapplicableCallableReferenceMemberDoesNotMaskExtensionAmbiguity() throws {
        _ = try semaContext(from: """
        interface Left
        interface Right
        class Both : Left, Right
        fun (() -> Int).callBy(value: Left): String = "left"
        fun (() -> Int).callBy(value: Right): String = "right"
        fun target(): Int = 7
        fun check(): String = (::target).callBy(Both())
        """, expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: true)
    }

    @Test func applicableCallableReferenceMemberWinsBeforeExpectedReturnType() throws {
        _ = try semaContext(from: """
        import kotlin.reflect.KParameter
        fun (() -> Int).callBy(args: Map<KParameter, Any?>): String = "extension"
        fun target(): Int = 7
        fun check(): String = (::target).callBy(emptyMap())
        """, expecting: [.error("KSWIFTK-SEMA-0469")], includeStdlib: true)
    }

    @Test(arguments: [EmitMode.kirDump])
    func boundCallByContextualizesEmptyMap(mode: EmitMode) throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.*
        class Sample { fun value(): Int = 42 }
        fun check() {
            val bound = Sample()::value
            val inferred: Int = bound.callBy(emptyMap())
            val explicit: Int = bound.callBy(emptyMap<KParameter, Any?>())
            val cast = bound as KFunction<*>
            val erased: Any? = cast.callBy(emptyMap())
        }
        """, emit: mode, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [EmitMode.kirDump])
    func incompatibleMapKeyTypeStillReportsAnError(mode: EmitMode) throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.*
        class Sample { fun value(): Int = 42 }
        fun check() {
            val bound = Sample()::value
            bound.callBy(emptyMap<String, Any?>())
        }
        """, expecting: [.error(atLeast: true)], emit: mode, includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
    }
}

@Suite
struct CallableReferenceCallByExtensionTests {
    private func check(_ sources: [String], mode: EmitMode, expectsError: Bool = false) throws {
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: mode, includeStdlib: true)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError == expectsError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
        }
    }

    @Test(arguments: [EmitMode.kirDump])
    func stringExtensionsKeepTheirExpectedArgumentAndReturnTypes(mode: EmitMode) throws {
        try check(["""
        import kotlin.reflect.*
        fun (() -> Int).callBy(label: String): String = "custom:" + label
        fun (() -> Int).withLabel(label: String): String = "control:" + label
        fun <T : String> label(): T = "generic" as T
        fun value(): Int = 42
        fun check() {
            val ref = ::value
            val control: String = ref.withLabel("x")
            val custom: String = ref.callBy("x")
            val generic: String = ref.callBy(label())
            val member: Int = ref.callBy(emptyMap())
            val explicit: Int = ref.callBy(emptyMap<KParameter, Any?>())
            val erased: Any? = (ref as KFunction<*>).callBy(emptyMap())
        }
        """], mode: mode)
    }

    @Test(arguments: [EmitMode.kirDump])
    func mapExtensionDoesNotDisplaceApplicableReflectiveMember(mode: EmitMode) throws {
        try check(["""
        import kotlin.reflect.*
        fun (() -> Int).callBy(args: Map<String, Any?>): String = "custom"
        fun value(): Int = 42
        fun check() {
            val ref = ::value
            val custom: String = ref.callBy(emptyMap<String, Any?>())
            val populated: String = ref.callBy(mapOf("label" to 1))
            val member: Int = ref.callBy(emptyMap())
            val explicit: Int = ref.callBy(emptyMap<KParameter, Any?>())
        }
        """], mode: mode)
    }

    @Test(arguments: [EmitMode.kirDump])
    func explicitlyImportedExtensionIsVisible(mode: EmitMode) throws {
        try check(["""
        package extras
        fun (() -> Int).callBy(label: String): String = label
        """, """
        package consumer
        import extras.callBy
        fun value(): Int = 42
        fun check(): String = (::value).callBy("imported")
        """], mode: mode)
    }

    @Test(arguments: [EmitMode.kirDump])
    func unimportedExtensionDoesNotBecomeVisible(mode: EmitMode) throws {
        try check(["""
        package extras
        fun (() -> Int).callBy(label: String): String = label
        """, """
        package consumer
        fun value(): Int = 42
        fun check(): String = (::value).callBy("unimported")
        """], mode: mode, expectsError: true)
    }

    @Test(arguments: [EmitMode.kirDump])
    func inapplicableExtensionDoesNotAllowAnInvalidMemberMap(mode: EmitMode) throws {
        try check(["""
        import kotlin.reflect.*
        fun (() -> Int).callBy(label: Boolean): String = "custom"
        fun value(): Int = 42
        fun check() { (::value).callBy(emptyMap<String, Any?>()) }
        """], mode: mode, expectsError: true)
    }
}

@Suite(.serialized)
struct CallableReferenceExplicitInvokeTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test
    func referencesKeepCallableSignaturesAndReflectionMembers() throws {
        let source = try String(contentsOf: repository.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/callable_reference_explicit_invoke.kt"), encoding: .utf8)
        let context = try frontend([source], fromSource: false)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let invoke = context.interner.intern("invoke")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: context) else { return nil }
            let callee: InternedString
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                callee = name
            default:
                return nil
            }
            guard callee == invoke else { return nil }
            return id
        }
        let bound = calls.compactMap { sema.bindings.callableValueCalls[$0] }
        #expect(calls.count == 25)
        #expect(bound.count == 24)
        #expect(bound.allSatisfy { binding in
            if case .functionType = sema.types.kind(of: binding.functionType) { return true }
            return false
        })
    }

    @Test
    func invalidCallsReportTheirOwnArgumentsAndNullableReceiver() throws {
        let bodies: [(String, String)] = [
            ("val r = ::add; r.invoke(1)", "KSWIFTK-SEMA-0480"),
            ("val r = ::add; r.invoke(1, 2, 3)", "KSWIFTK-SEMA-0002"),
            ("val r = ::add; r.invoke(\"bad\", 2)", "KSWIFTK-SEMA-0473"),
            ("val r = ::add; val result: String = r.invoke(1, 2)", "KSWIFTK-SEMA-0468"),
            ("val r = ::add; r.invoke(a = 1, b = 2)", "KSWIFTK-SEMA-0002"),
            ("val r = ::add; r.invoke(*intArrayOf(1, 2))", "KSWIFTK-SEMA-0002"),
            ("val r: ((Int, Int) -> Int)? = null; r.invoke(1, 2)", "KSWIFTK-SEMA-0026"),
            ("val r = if (true) ::add else null; r.invoke(1, 2)", "KSWIFTK-SEMA-0026"),
            ("val r = Int::bump; r.invoke(1)", "KSWIFTK-SEMA-0480"),
            ("val r = ::asByte; r.invoke(128)", "KSWIFTK-SEMA-0473"),
        ]
        let context = try frontend(bodies.enumerated().map { index, body in
            """
            package probe\(index)
            fun add(a: Int, b: Int): Int = a + b
            fun Int.bump(value: Int): Int = this + value
            fun asByte(value: Byte): Int = value.toInt()
            fun bad() { \(body.0) }
            """
        }, fromSource: false)
        for (index, body) in bodies.enumerated() {
            let file = try #require(context.sourceManager.fileID(forPath: "/tmp/callable-reference-invoke-\(index).kt"))
            #expect(context.diagnostics.diagnostics.contains {
                $0.severity == .error && $0.code == body.1 && $0.primaryRange?.start.file == file
            }, "\(body.0): \(context.diagnostics.diagnostics)")
        }
    }

    private func frontend(_ sources: [String], fromSource: Bool) throws -> CompilationContext {
        let paths = sources.indices.map { "/tmp/callable-reference-invoke-\($0).kt" }
        let stdlib: String?
        if fromSource {
            stdlib = nil
        } else {
            TestStdlibCache.shared.prepare()
            stdlib = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        return CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "CallableReferenceInvoke", inputs: paths, outputPath: "/tmp/callable-reference-invoke", emit: .kirDump,
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib, allowDefaultStdlibLibrary: !fromSource
        ), inMemorySources: Dictionary(uniqueKeysWithValues: zip(paths, sources.map { Data($0.utf8) }))).context
    }
}
