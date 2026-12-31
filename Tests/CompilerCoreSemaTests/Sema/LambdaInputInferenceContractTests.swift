@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct AnnotatedAnonymousFunctionInputInferenceTests {
    @Test(arguments: [
        """
        fun <P> make(r: (P) -> Unit, p: P) {
            make(fun(x: P) {}, 1)
        }
        """,
        """
        fun <P> make(r: (P, P) -> Unit, p: P) {
            make(fun(x: P, y) {}, 1)
        }
        """,
    ])
    func annotatedInputConstrainsRecursiveCall(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error("KSWIFTK-TYPE-0001")])
    }

    @Test(arguments: [
        """
        fun <P> make(r: (P) -> Unit, p: P) {
            make(fun(x: P) {}, p)
        }
        """,
        """
        fun <P> make(r: (P, P) -> Unit, p: P) {
            make(fun(x: P, y) {}, p)
        }
        """,
        """
        fun <P> make(r: (P) -> Unit, p: P) {
            make(fun(x: Int) {}, 1)
        }
        """,
        """
        fun <P> make(r: (P) -> Unit, p: P) {
            make(fun(x) {}, 1)
        }
        """,
    ])
    func applicableAnonymousFunctionInputsRemainValid(source: String) throws {
        _ = try semaContext(from: source)
    }
}

@Suite
struct ContextualLambdaCandidateContractTests {
    @Test
    func singleResultContextAndOverloadedAnnotationBindTheirExpectedInputs() throws {
        let ctx = try semaContext(from: """
        fun <T> transform(f: (T) -> T): T = "value" as T
        fun <T> consume(value: T): T = value
        fun single(): String = consume<String>(transform { it })
        fun choose(f: (Int) -> Int): Int = f(1)
        fun choose(f: (String) -> String, extra: Boolean = true): String = f("value")
        fun multiple(): String = choose(f = { x: String -> x })
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let transform = try #require(nameRefCallExprID(named: "transform", in: ast, interner: ctx.interner))
        let choose = try #require(nameRefCallExprID(named: "choose", in: ast, interner: ctx.interner))
        let singleBinding = try #require(sema.bindings.callBinding(for: transform))
        #expect(singleBinding.chosenCallee == ctx.symbol("transform"))
        #expect(singleBinding.substitutedTypeArguments == [sema.types.stringType])
        #expect(singleBinding.parameterMapping == [0: 0])
        #expect(sema.bindings.exprType(for: transform) == sema.types.stringType)

        let multipleBinding = try #require(sema.bindings.callBinding(for: choose))
        let signature = try #require(sema.symbols.functionSignature(for: multipleBinding.chosenCallee))
        #expect(signature.parameterTypes.count == 2)
        #expect(signature.returnType == sema.types.stringType)
        #expect(multipleBinding.parameterMapping == [0: 0])
        #expect(sema.bindings.exprType(for: choose) == sema.types.stringType)

        for call in [transform, choose] {
            guard case let .call(_, _, args, _) = ast.arena.expr(call) else {
                Issue.record("Expected a call with lambda argument")
                continue
            }
            let lambda = try #require(args.first?.expr)
            let type = try #require(sema.bindings.exprType(for: lambda))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("Expected inferred lambda function type")
                continue
            }
            #expect(function.params == [sema.types.stringType])
            #expect(function.returnType == sema.types.stringType)
        }
    }
}

@Suite
struct EchoedLambdaInputInferenceTests {
    @Test(arguments: [
        """
        interface C<in P>
        class Impl<P>(val r: (P) -> Unit) : C<P>
        fun f(): C<Int> = Impl({ x -> })
        """,
        """
        interface C<in P>
        class Impl<P>(val r: (P) -> Unit) : C<P>
        fun f(): C<Int> = Impl({ })
        """,
        """
        interface C<in P>
        class Box<T>
        class Impl<P>(val r: (Box<P>) -> Unit) : C<P>
        fun f(): C<Int> = Impl({ x -> })
        """,
        """
        interface C<in P>
        class Impl<P>(val r: P.() -> Unit) : C<P>
        fun f(): C<Int> = Impl({ })
        """,
        """
        interface C<in P>
        class Impl<P>(val r: context(P) () -> Unit) : C<P>
        fun f(): C<Int> = Impl({ })
        """,
        """
        interface C<in P>
        class Impl<P>(val r: suspend (P) -> Unit) : C<P>
        fun f(): C<Int> = Impl({ x -> })
        """,
        """
        interface C<in P>
        class Impl<P>(val r: (P, Int) -> Unit) : C<P>
        fun f(): C<Int> = Impl({ x, y: Int -> })
        """,
        """
        interface C<in P>
        class Impl<P>(val r: (P, P) -> Unit) : C<P>
        fun f(): C<Int> = Impl({ x: Int, y -> })
        """,
        """
        interface C<in P>
        fun <P> make(r: (P) -> Unit): C<P> = make(r)
        fun f(): C<Int> = make({ x -> })
        """,
        """
        interface C<in P>
        fun <P> make(r: (P) -> Unit): C<P> {
            val c: C<Int> = make({ x -> })
            return make(r)
        }
        """,
        """
        interface C<in P>
        class Impl<P>(val r: (P) -> Unit) : C<P>
        fun f(): C<Int> = Impl(fun(x) {})
        """,
        """
        interface C<in P>
        class Impl<P>(val r: (P) -> P) : C<P>
        fun f(): C<Int> = Impl({ x -> x })
        """,
        """
        interface C<in P>
        class Outer {
            class Impl<P>(val r: (P) -> Unit) : C<P>
        }
        fun f(): C<Int> = Outer.Impl({ x -> })
        """,
        """
        interface Clause<in P, out Q>
        class ClauseImpl<P, Q>(val ready: (Any, P) -> Boolean, val value: (P) -> Q) : Clause<P, Q>
        fun isReady(status: Int): Boolean = status == 0
        class Lock
        val Lock.onLock: Clause<Any?, Lock>
            get() = ClauseImpl({ token, owner -> isReady(token.hashCode() - token.hashCode()) }, { this })
        """,
        """
        class Impl<P>(val r: (P) -> Unit)
        class Owner<P> {
            fun f() { Impl({ x: P -> }) }
        }
        """,
        """
        fun <P> make(r: (P) -> Unit) {
            make({ x: P -> })
        }
        """,
        """
        interface C<in P, out Q>
        class Impl<P, Q>(val r: (Any, P) -> Boolean, val v: (P) -> Q) : C<P, Q>
        class Foo<T>
        val Foo<*>.clause: C<Any?, Foo<*>>
            get() = Impl({ t, x -> t === x }, { this })
        """,
        """
        interface C<in P, out Q>
        class Impl<P, Q>(val r: (Any, P) -> Boolean, val v: (P) -> Q) : C<P, Q>
        class Lock
        val Lock.clause: C<Any?, Lock>
            get() = Impl({ t, x -> t === x }, { this })
        """,
    ])
    func expectedTypeInfersTypeArgumentOfUnannotatedLambda(source: String) throws {
        _ = try semaContext(from: source)
    }

    @Test(arguments: [
        """
        class Impl<P>(val r: (P) -> Unit)
        fun f() { Impl({ x -> }) }
        """,
        """
        fun <P> make(r: (P) -> Unit) {}
        fun f() { make({ x -> }) }
        """,
    ])
    func echoedLambdaInputAloneIsNotInferenceEvidence(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-INFER")])
    }

    @Test(arguments: [
        (
            """
            interface C<in P>
            fun <P> make(r: (P) -> Unit): C<P> {
                val c: C<Int> = make({ x: P -> })
                return make(r)
            }
            """,
            "KSWIFTK-SEMA-0025"
        ),
        (
            """
            interface C<in P>
            fun <P> make(r: (P, P) -> Unit): C<P> {
                val c: C<Int> = make({ x: P, y -> })
                return make(r)
            }
            """,
            "KSWIFTK-SEMA-0025"
        ),
        (
            """
            fun <P> make(r: (P) -> Unit, p: P) {
                make({ x: P -> }, 1)
            }
            """,
            "KSWIFTK-TYPE-0001"
        ),
        (
            """
            fun <P> make(r: (P, P) -> Unit, p: P) {
                make({ x: P, y -> }, 1)
            }
            """,
            "KSWIFTK-TYPE-0001"
        ),
        (
            """
            interface C<in P>
            class Impl<P>(val r: (P) -> Unit) : C<P>
            fun f(): C<Int> = Impl({ x: String -> })
            """,
            "KSWIFTK-SEMA-0469"
        ),
    ])
    func annotatedLambdaInputRemainsInferenceEvidence(source: String, code: String) throws {
        _ = try semaContext(from: source, expecting: [.error(code)])
    }
}

#if canImport(Testing)
@Suite
struct ContextualNullableAccumulatorTests {
    private static let declarations = """
    class Entry<T>(val value: T)
    fun <T, R> Entry<T>.accumulate(seed: R, step: (R, T) -> R): R = step(seed, value)
    """

    @Test
    func nullableExpectedResultContextualizesGenericLambdaInputs() throws {
        let source = """
        \(Self.declarations)
        fun run(): Int? = Entry(2).accumulate(null) { seed, value -> (seed ?: 0) + value }
        fun implicit(): String? = accept(null) { it ?: "empty" }
        fun <R> accept(seed: R, step: (R) -> R): R = step(seed)
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let inputTypes: [[TypeID]] = ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            guard case .lambdaLiteral = ast.arena.expr(id),
                  let type = sema.bindings.exprType(for: id),
                  case let .functionType(function) = sema.types.kind(of: type)
            else { return nil }
            return function.params
        }
        #expect(inputTypes.contains([sema.types.makeNullable(sema.types.intType), sema.types.intType]))
        #expect(inputTypes.contains([sema.types.makeNullable(sema.types.stringType)]))
    }

    @Test
    func incompatibleAccumulatorContextsStillRejectNullSeed() throws {
        for (declaration, diagnostic) in [
            ("fun run() = Entry(2).accumulate(null) { seed, value -> (seed ?: 0) + value }", "KSWIFTK-SEMA-0469"),
            ("fun run(): Int = Entry(2).accumulate(null) { seed, value -> (seed ?: 0) + value }", "KSWIFTK-SEMA-0469"),
            ("fun run(): Any? = Entry(2).accumulate(null) { seed, value -> (seed ?: 0) + value }", "KSWIFTK-SEMA-0002"),
        ] {
            _ = try semaContext(
                from: [Self.declarations + "\n" + declaration],
                expecting: [.anySeverity(diagnostic, atLeast: true)],
                includeStdlib: false
            )
        }
    }
}
#endif
