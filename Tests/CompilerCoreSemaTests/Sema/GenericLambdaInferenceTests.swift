#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct GenericConstructorLambdaInputInferenceTests {
    // Keep the Sema gate focused; source/artifact compilation is covered by the CLI case.
    private func checkSources(
        _ sources: [String], expecting expected: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        var result: CompilationContext?
        // kotlin.CharSequence is intentionally omitted: the compiler registers
        // a synthetic shell for it during bootstrap, and redeclaring it in user
        // source must keep surfacing KSWIFTK-SEMA-0001.
        let ctx = try semaContext(
            from: sources + ["package kotlin\nobject Unit\nabstract class Number"],
            expecting: expected, includeStdlib: false
        )
        result = ctx
        return try #require(result)
    }

    private static let acceptedBodies: [String] = [
        "Host().accept(\"\", Holder { value: String -> Unit })",
        "val holder = Holder { value: String -> Unit }; Host().accept(\"\", holder)",
        "val holder = Holder { value: String -> Unit }; requiresString(holder)",
        "Host().accept<String>(\"\", Holder { value: String -> Unit })",
        "val holder: Holder<String> = Holder { value: String -> Unit }; Host().accept(\"\", holder)",
        "val holder = Holder<String> { value: String -> Unit }; requiresString(holder)",
        "val holder = Holder { value: String -> value.length }; requiresString(holder)",
    ]

    @Test
    func infersConstructorFromExplicitLambdaInput() throws {
        let sources = Self.acceptedBodies.enumerated().map { index, body in
            """
            package accepted\(index)
            class Holder<T>(val action: (T) -> Unit)
            class Host {
                fun <T> accept(value: T, holder: Holder<T>) {}
            }
            fun requiresString(holder: Holder<String>) {}
            fun sample() { \(body) }
            """
        }
        let ctx = try checkSources(sources)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let inputPaths = Set(ctx.options.inputs)
        var constructorCount = 0
        var lambdaCount = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let expression = ast.arena.expr(id),
                  let range = ast.arena.exprRange(id),
                  inputPaths.contains(ctx.sourceManager.path(of: range.start.file))
            else { continue }
            switch expression {
            case let .call(callee, _, _, _):
                guard case let .nameRef(name, _) = ast.arena.expr(callee),
                      name == ctx.interner.intern("Holder")
                else { continue }
                let type = try #require(sema.bindings.exprType(for: id))
                guard case let .classType(holder) = sema.types.kind(of: type) else {
                    Issue.record("Expected a Holder class type")
                    continue
                }
                #expect(holder.args == [.invariant(sema.types.stringType)])
                constructorCount += 1
            case .lambdaLiteral:
                let type = try #require(sema.bindings.exprType(for: id))
                guard case let .functionType(callback) = sema.types.kind(of: type) else {
                    Issue.record("Expected a callback function type")
                    continue
                }
                #expect(callback.params == [sema.types.stringType])
                #expect(callback.returnType == sema.types.unitType)
                lambdaCount += 1
            default:
                break
            }
        }
        #expect(constructorCount == Self.acceptedBodies.count)
        #expect(lambdaCount == Self.acceptedBodies.count)
    }

    private static let rejectedDeclarations: [String] = [
        "fun sample() { val holder = Holder<Int> { value: String -> Unit } }",
        "fun sample() { Host().accept<String>(7, Holder { value: String -> Unit }) }",
        "fun sample() { val holder = Holder { value: String -> Unit }; val typed: Holder<Any> = holder }",
        "fun <T> sample(): Holder<T> = Holder<T> { value: String -> Unit }",
        "fun <T> sample() { val action: (T) -> Unit = { value: String -> Unit } }",
        "class Bounded<T : Number>(val value: T, val action: (T) -> Unit); fun sample() { val holder = Bounded(\"wrong\") { value: String -> Unit } }",
        "class Bounded<T : Number>(val value: T, val action: (T) -> Unit); fun sample() { val holder = Bounded(7) { value: String -> Unit } }",
        "fun sample() { val holder = Holder<String?> { value: String -> Unit } }",
        "fun sample() { val holder = Holder { value -> Unit } }",
        "class Owner<T>(val action: (T) -> Unit) { fun sample() { val holder = Owner { value -> Unit } } }",
        "class Token<A>(val value: A); class Owner<T, U>(val action: (T) -> Unit, val data: U) { fun sample(data: Token<T>) { val holder = Owner({ value -> Unit }, data) } }",
        "class Token<A>(val value: A); class Owner<T, U>(val action: (T) -> Unit, val data: U) { fun sample(data: Token<T>) { val holder: Owner<*, Token<T>> = Owner({ value -> Unit }, data) } }",
    ]

    @Test
    func rejectsIncompatibleOrUninferredInputs() throws {
        let sources = Self.rejectedDeclarations.enumerated().map { index, declaration in
            """
            package rejected\(index)
            class Holder<T>(val action: (T) -> Unit)
            class Host {
                fun <T> accept(value: T, holder: Holder<T>) {}
            }
            \(declaration)
            """
        }
        let ctx = try checkSources(sources, expecting: [.error(atLeast: true)])
        for (index, path) in ctx.options.inputs.dropLast().enumerated() {
            let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
            #expect(!errors.isEmpty, "Invalid callback input must be rejected: \(Self.rejectedDeclarations[index])")
        }
    }

    private static let validControls: [String] = [
        """
        class Holder<T>(val action: (T) -> Unit)
        fun <T> sample(value: T) {
            val holder = Holder { input: T -> Unit }
            val typed: Holder<T> = holder
        }
        """,
        """
        class Holder<T : CharSequence>(val action: (T) -> Unit)
        fun sample() {
            val holder = Holder { input: String -> Unit }
            val typed: Holder<String> = holder
        }
        """,
        """
        class Holder<T>(val action: (T) -> Unit) {
            fun again() {
                val holder = Holder { input: T -> Unit }
                val typed: Holder<T> = holder
            }
            fun withExpectedType(): Holder<T> = Holder { input: T -> Unit }
            fun unannotatedExpected(): Holder<T> = Holder { input -> Unit }
            fun explicit() { val holder = Holder<T> { input -> Unit } }
            fun stored() { val holder = Holder(action) }
        }
        """,
        """
        class Holder<T : Number>(val action: (T) -> Unit)
        fun sample() { val holder = Holder { input: Int -> Unit } }
        """,
        """
        class Holder<T>(val action: (T) -> Unit)
        fun <T : Number> factory(action: (T) -> Unit): Holder<T> = Holder(action)
        fun sample() { val holder = factory { input: Int -> Unit } }
        """,
        """
        class Factory<R> { fun <T : Number> make(action: (T) -> R) {} }
        fun sample() { Factory<Unit>().make { input: Int -> Unit } }
        """,
        """
        class Holder<T>(val first: (T) -> Unit, val second: (T) -> Unit)
        fun sample() {
            val holder = Holder({ input -> Unit }, { input: String -> Unit })
            val typed: Holder<String> = holder
            val reversed = Holder({ input: String -> Unit }, { input -> Unit })
            val reversedTyped: Holder<String> = reversed
        }
        """,
        """
        class Holder<T>(val value: T)
        class Host { fun <T> accept(value: T, holder: Holder<T>) {} }
        fun sample() { Host().accept("", Holder("")) }
        """,
    ]

    @Test
    func preservesValidBoundsAndOrdinaryConstructors() throws {
        let sources = Self.validControls.enumerated().map { index, source in
            "package control\(index)\n" + source
        }
        let ctx = try checkSources(sources)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }
}

@Suite
struct GenericFunctionLambdaInputInferenceTests {
    private func checkSources(_ sources: [String]) throws -> (context: CompilationContext, paths: [String]) {
        var result: CompilationContext?
        var inputPaths: [String] = []
        try withTemporaryFiles(contents: sources + ["package kotlin\nobject Unit"]) { paths in
            inputPaths = Array(paths.dropLast())
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            result = ctx
        }
        return (try #require(result), inputPaths)
    }

    @Test
    func infersGenericFunctionTypesFromExplicitLambdaInputs() throws {
        let fixture = try checkSources([
            """
            package accepted
            fun <A> fold(seed: A, step: (Int, A) -> A): A = step(1, seed)
            fun <T> choose(seed: T?, step: (T) -> T?): T? = seed

            fun <A> overloaded(seed: A, step: (Int, A) -> A): A = step(1, seed)
            fun overloaded(seed: Int, step: (Int, String) -> String): String = step(1, "")

            fun sample(): Long? {
                val inferred = fold(0) { element: Int, accumulator: Long -> accumulator + element }
                val explicit = fold<Long>(0) { element: Int, accumulator: Long -> accumulator + element }
                val longSeed = fold(0L) { element: Int, accumulator: Long -> accumulator + element }
                val intSeed = fold(0) { element: Int, accumulator: Int -> accumulator + element }
                val selected = overloaded(0) { element: Int, accumulator: Long -> accumulator + element }
                val nullable: Long? = choose(null) { value: Long -> value }
                return nullable
            }
            """,
            """
            package rejected
            fun <A> fold(seed: A, step: (Int, A) -> A): A = step(1, seed)
            fun sample() {
                val seed: Int = 0
                fold(seed) { element: Int, accumulator: Long -> accumulator + element }
            }
            """,
            """
            package ambiguous
            fun <T> select(marker: Int = 0, step: (T) -> Unit) {}
            fun <T> select(marker: String = "", step: (T) -> Unit) {}
            fun sample() { select { value: String -> Unit } }
            """,
        ])

        let ctx = fixture.context
        let acceptedPath = fixture.paths[0]
        let acceptedErrors = diagnosticsForPath(acceptedPath, in: ctx).filter { $0.severity == .error }
        #expect(acceptedErrors.isEmpty, "Expected typed lambda inputs to infer the generic call arguments, got: \(acceptedErrors)")

        let rejectedErrors = diagnosticsForPath(fixture.paths[1], in: ctx).filter { $0.severity == .error }
        #expect(!rejectedErrors.isEmpty, "A typed nonconstant Int seed must not widen to Long")

        let ambiguousErrors = diagnosticsForPath(fixture.paths[2], in: ctx).filter { $0.severity == .error }
        #expect(
            ambiguousErrors.contains { $0.code == "KSWIFTK-SEMA-0003" },
            "An explicitly typed generic call with equally applicable candidates must remain ambiguous: \(ambiguousErrors)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var foldTypeArguments: [TypeID] = []
        var selectedOverload: SymbolID?
        var nullableTypeArgument: TypeID?
        for index in ast.arena.exprs.indices {
            let expressionID = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(expressionID),
                  ctx.sourceManager.path(of: range.start.file) == acceptedPath,
                  case let .call(callee, _, _, _) = ast.arena.expr(expressionID),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  let binding = sema.bindings.callBinding(for: expressionID),
                  let symbol = sema.symbols.symbol(binding.chosenCallee)
            else { continue }
            switch ctx.interner.resolve(name) {
            case "fold":
                foldTypeArguments.append(contentsOf: binding.substitutedTypeArguments)
            case "overloaded":
                selectedOverload = binding.chosenCallee
                #expect(binding.substitutedTypeArguments == [sema.types.longType])
            case "choose":
                nullableTypeArgument = binding.substitutedTypeArguments.first
            default:
                break
            }
            _ = symbol
        }
        #expect(foldTypeArguments.count == 4)
        #expect(Array(foldTypeArguments.prefix(3)) == Array(repeating: sema.types.longType, count: 3))
        #expect(foldTypeArguments.last == sema.types.intType)
        #expect(selectedOverload != nil)
        #expect(nullableTypeArgument == sema.types.longType)
    }

    @Test
    func nonLambdaArgumentPinsReturnOnlyVariableInSiblingLambda() throws {
        let fixture = try checkSources([
            """
            package flows.internal

            interface Collector<R> { fun emit(value: R) }

            fun <R, T> Collector<R>.combineProbe(
                flows: Array<out T>,
                arrayFactory: () -> Array<T?>?,
                transform: Collector<R>.(Array<T>) -> Unit
            ): Unit { }
            """,
            """
            import flows.internal.*

            fun <X> nulls(size: Int): Array<X?>? = null

            fun Collector<Int>.driver(flows: Array<out String>) {
                combineProbe(flows, { nulls(flows.size) }, { emit(1) })
            }
            """,
        ])
        let errors = diagnosticsForPath(fixture.paths[1], in: fixture.context)
            .filter { $0.severity == .error }
        #expect(
            errors.isEmpty,
            "Expected the factory lambda's expected type to carry T bound from `flows`, got: \(errors)"
        )
    }
}

/// KSP-CAP-008: generic receiver `T.() -> Unit` lambdas must be type-checked
/// with the concrete call-site receiver type substituted for `T`, so that
/// unqualified member access in the lambda body resolves against the actual
/// receiver and assignments to `var` properties do not trigger a false-positive
/// `KSWIFTK-SEMA-0014`.
@Suite
struct GenericReceiverLambdaTypeInferenceTests {

    private static let sources: [String] = [
        """
        package sample0
        val myValue: String = "lexical"

        class MutableBox<T> {
            var myValue: T? = null
        }

        fun <T> T.apply2(block: T.() -> Unit): T {
            block()
            return this
        }

        fun useApply2(): MutableBox<Int> = MutableBox<Int>().apply2 { myValue = 42 }

        fun useApply2WithLexicalShadow(): MutableBox<Int> = MutableBox<Int>().apply2 { myValue = 42 }
        """,
        """
        package sample1
        class MutableBox<T> {
            var myValue: T? = null
        }

        fun <T, R> T.run2(block: T.() -> R): R = block()

        fun useRun2(): Int = MutableBox<Int>().run2 {
            myValue = 100
            myValue ?: 0
        }
        """,
        """
        package sample2
        class MutableBox<T> {
            var myValue: T? = null
        }

        fun <T, R> with2(receiver: T, block: T.() -> R): R = receiver.block()

        fun useWith2(): Int {
            val box = MutableBox<Int>()
            return with2(box) {
                myValue = 99
                myValue ?: 0
            }
        }
        """,
        """
        package sample3
        class ConcreteBox {
            var myValue: Int? = null
        }

        fun ConcreteBox.apply2(block: ConcreteBox.() -> Unit): ConcreteBox {
            block()
            return this
        }

        fun useConcrete(): ConcreteBox = ConcreteBox().apply2 { myValue = 42 }
        """,
        """
        package sample4
        class Holder {
            fun <T : Any> get(key: T): T = key
            fun <T : Any> getOrNull(key: T): T? = key
            fun <T : Any> remove(key: T) {}
        }
        fun <T : Any> Holder.take(key: T): T = get(key).also { remove(key) }
        fun <T : Any> Holder.takeOrNull(key: T): T? = getOrNull(key).also { remove(key) }
        fun <T : Any> Holder.takeSafe(key: T): T? = getOrNull(key)?.also { remove(key) }
        """,
        """
        package sample5
        class Key<T : Any>(val value: T)
        class Holder {
            fun <T : Any> get(key: Key<T>): T = key.value
            fun <T : Any> getOrNull(key: Key<T>): T? = key.value
            fun <T : Any> remove(key: Key<T>) {}
        }
        fun <T : Any> Holder.take(key: Key<T>): T = get(key).also { remove(key) }
        fun <T : Any> Holder.takeOrNull(key: Key<T>): T? = getOrNull(key).also { remove(key) }
        """,
        """
        package sample6
        fun <T> T.observe(block: (T) -> Unit): T { block(this); return this }
        fun <T : Any> T?.observeNonNull(block: (T) -> Unit): T? {
            if (this != null) block(this)
            return this
        }
        fun <T : Any> preserve(value: T?): T? = value.observe { val copy: T? = it }
        fun <T : Any> project(value: T?): T? = value.observeNonNull { val copy: T = it }
        fun <T : Any> chained(value: T?): T? = value.also { val copy: T? = it }
            .apply { val copy: T? = this }
            .let { it }

        open class BoundBox<T>(val value: T)
        class IntBox : BoundBox<Int>(1)
        fun <T> BoundBox<T>.mapBound(block: (T) -> T): T = block(value)
        fun useDirect(): Int = BoundBox<Int>(1).mapBound { it + 1 }
        fun useLifted(): Int = IntBox().mapBound { it + 1 }
        """
    ]

    @Test
    func testSharedReceiverLambdaProgramsTypeCheck() throws {
        let ctx = try semaContext(from: Self.sources, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    // KUU-4456: two generic extension overloads whose lambda parameters are
    // receiver functions (`Ck<T>.() -> Unit`) disagree on the expected type, so
    // the literal is first checked without one. The chosen candidate's receiver
    // must still steer both the call-argument constraint and the body's `this`.
    @Test func testOverloadSetReceiverLambdaAdoptsChosenReceiver() throws {
        let ctx = try semaContext(
            from: [
            """
            package sample
            sealed class Assert<out T>(val v: T)
            class A2<T>(v: T) : Assert<T>(v)
            class Ck<T> { val size = 0 }

            fun <T> Assert<Iterable<T>>.coll(check: Ck<T>.() -> Unit) = Unit
            fun <T> Assert<Sequence<T>>.coll(check: Ck<T>.() -> Unit) = Unit

            fun <E> Assert<Iterable<E>>.none(f: (Assert<E>) -> Unit) =
                coll { println(size) }

            fun <E> Assert<Iterable<E>>.noneNamed(f: (Assert<E>) -> Unit) =
                coll(check = { println(this.size) })

            fun <E> Assert<Sequence<E>>.noneSeq(f: (Assert<E>) -> Unit) =
                coll { println(size) }
            """
        ],
            includeStdlib: true
        )
        let errors = ctx.errorDiagnostics
        #expect(
            errors.isEmpty,
            "Receiver lambda must adopt the chosen overload's Ck<T> receiver, got: \(errors)"
        )
    }

    // A function *value* cannot adopt a receiver shape: `() -> Unit` is not a
    // `Ck<T>.() -> Unit`, and overload resolution must still reject it.
    @Test func testOverloadSetRejectsNonReceiverFunctionValue() throws {
        let ctx = try semaContext(
            from: [
            """
            package sample
            sealed class Assert<out T>(val v: T)
            class Ck<T> { val size = 0 }

            fun <T> Assert<Iterable<T>>.coll(check: Ck<T>.() -> Unit) = Unit
            fun <T> Assert<Sequence<T>>.coll(check: Ck<T>.() -> Unit) = Unit

            fun <E> Assert<Iterable<E>>.none(f: (Assert<E>) -> Unit) {
                val plain: () -> Unit = { }
                coll(plain)
            }
            """
            ],
            expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)],
            includeStdlib: true
        )
        let errors = ctx.errorDiagnostics
        #expect(
            errors.contains { $0.code == "KSWIFTK-SEMA-0473" },
            "() -> Unit value must not satisfy Ck<T>.() -> Unit, got: \(errors)"
        )
    }
}
#endif
