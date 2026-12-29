@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct TypeParameterUpperBoundArgumentTests {
    @Test func signatureAndSymbolBoundsKeepDuplicatesFromSkippingDistinctChecks() {
        let (ctx, symbols, types, interner) = makeSemaModule()
        let name = interner.intern("T")
        let parameter = symbols.define(kind: .typeParameter, name: name, fqName: [name],
                                       declSite: nil, visibility: .public, flags: [])
        let signature = FunctionSignature(
            parameterTypes: [], returnType: types.unitType, typeParameterSymbols: [parameter],
            typeParameterUpperBoundsList: [[types.anyType, types.anyType]]
        )
        symbols.setTypeParameterUpperBounds([types.anyType, types.stringType], for: parameter)
        #expect(signature.upperBounds(at: 0) == [types.anyType, types.anyType])
        #expect(signature.upperBounds(at: -1).isEmpty)
        #expect(signature.upperBounds(at: 1).isEmpty)

        let variable = TypeVarID(rawValue: 0)
        let resolver = OverloadResolver()
        let range = makeRange(start: 0, end: 1)
        let typeVarBySymbol = [parameter: variable]
        #expect(resolver.checkTypeParameterBounds(
            signature: signature, substitution: [variable: types.stringType],
            typeVarBySymbol: typeVarBySymbol, range: range, ctx: ctx
        ) == nil)
        #expect(resolver.checkTypeParameterBounds(
            signature: signature, substitution: [variable: types.intType],
            typeVarBySymbol: typeVarBySymbol, range: range, ctx: ctx
        )?.code == "KSWIFTK-SEMA-BOUND")
        #expect(resolver.checkTypeParameterBounds(
            signature: signature, substitution: [variable: types.intType],
            typeVarBySymbol: typeVarBySymbol, starProjectedReceiverParameters: [parameter],
            range: range, ctx: ctx
        ) == nil)
    }

    @Test(arguments: [
        ("fun <T> probe(x: T): Any = x", true),
        ("fun <T : Any?> probe(x: T): Any = x", true),
        ("fun <T : Box?> probe(x: T): Any = x", true),
        ("fun <U, T : U> probe(x: T): Any = x", true),
        ("fun <T> probe(x: Cov<T>): Cov<Any> = x", true),
        ("fun <T> probe(x: () -> T): () -> Any = x", true),
        ("fun <T> probe(x: T): Any { val value: Any = x; return value }", true),
        ("fun <T> probe(x: T): Any = take(x)", true),
        ("fun <T : Any> probe(x: T): Any = x; fun <U : Box, T : U> dependent(x: T): Any = x", false),
        ("fun <T> probe(x: T): Any = x!!; fun <T> nullable(x: T): Any? = x; fun <T> inferred(x: T): T = identity(x)", false),
    ])
    func nonNullAnyRequiresDefinitelyNonNullTypeParameter(source: String, rejected: Bool) throws {
        let ctx = try semaContext(from: "open class Box; class Cov<out T>; fun take(x: Any): Any = x; fun <T> identity(x: T): T = x\n" + source,
                                  expecting: rejected ? [.error(atLeast: true)] : [], includeStdlib: false)
        #expect(ctx.diagnostics.hasError == rejected)
    }

    @Test func nestedBoundArgumentsAndReifiedSmartCasts() throws {
        let source = """
        import kotlinx.atomicfu.*
        import kotlin.coroutines.*

        class Ch {
            private sealed interface Slot {
                data object Empty : Slot
                data class Closed(val cause: Throwable?) : Slot
                sealed interface Task : Slot {
                    val continuation: Continuation<Unit>
                    fun resume()
                }
            }
            private val suspensionSlot: AtomicRef<Slot> = atomic(Slot.Empty)

            private inline fun <reified TaskType : Slot.Task> trySuspend(slot: TaskType) {
                val previous = suspensionSlot.value
                if (previous !is Slot.Closed) {
                    if (!suspensionSlot.compareAndSet(previous, slot)) { slot.resume() }
                }
            }

            private inline fun <reified Expected : Slot.Task> tryResume() {
                val current = suspensionSlot.value
                if (current is Expected && suspensionSlot.compareAndSet(current, Slot.Empty)) {
                    current.resume()
                }
            }
        }
        """
        // The atomicfu API comes from the bundled stdlib.
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let task = try #require(ctx.symbol("Ch.Slot.Task"))
        let taskType = sema.types.make(.classType(ClassType(classSymbol: task)))
        for name in ["trySuspend", "tryResume"] {
            let function = try #require(sema.symbols.lookup(fqName: ["Ch", name].map(ctx.interner.intern)))
            let signature = try #require(sema.symbols.functionSignature(for: function))
            let parameter = try #require(signature.typeParameterSymbols.first)
            #expect(sema.symbols.typeParameterUpperBounds(for: parameter) == [taskType])
        }
    }

    @Test(arguments: [false, true])
    func ordinaryParameterAcceptsNestedUpperBound(reified: Bool) throws {
        let modifiers = reified ? "inline" : ""
        let parameter = reified ? "reified T" : "T"
        let source = """
        package sample
        interface Slot
        class Host {
            interface Slot {
                interface Task : Slot
            }
            fun accept(value: Slot) {}
            \(modifiers) fun <\(parameter) : Slot.Task> forward(value: T) { accept(value) }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let function = try #require(ctx.symbol("sample.Host.forward"))
        let signature = try #require(sema.symbols.functionSignature(for: function))
        let typeParameter = try #require(signature.typeParameterSymbols.first)
        let bound = try #require(sema.symbols.typeParameterUpperBounds(for: typeParameter).first)
        guard case let .classType(type) = sema.types.kind(of: bound) else {
            Issue.record("Expected a resolved nominal upper bound")
            return
        }
        #expect(sema.symbols.symbol(type.classSymbol)?.fqName == ["sample", "Host", "Slot", "Task"].map(ctx.interner.intern))
    }

    @Test func functionBoundsResolveImportAliases() throws {
        let sources = [
            "package bounds; interface Base",
            """
            package sample
            import bounds.Base as Limit
            fun accept(value: Limit) {}
            fun <T : Limit> forward(value: T) { accept(value) }
            class Host {
                fun <T : Limit> forward(value: T) { accept(value) }
            }
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let base = try #require(ctx.symbol("bounds.Base"))
        let baseType = sema.types.make(.classType(ClassType(classSymbol: base)))
        for names in [["sample", "forward"], ["sample", "Host", "forward"]] {
            let function = try #require(sema.symbols.lookup(fqName: names.map(ctx.interner.intern)))
            let signature = try #require(sema.symbols.functionSignature(for: function))
            let parameter = try #require(signature.typeParameterSymbols.first)
            #expect(sema.symbols.typeParameterUpperBounds(for: parameter) == [baseType])
        }
    }

    @Test func upperBoundDoesNotAllowUnrelatedParameter() throws {
        let source = """
        interface Other
        class Host {
            interface Slot { interface Task : Slot }
            fun accept(value: Other) {}
            fun <T : Host.Slot.Task> forward(value: T) { accept(value) }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)], includeStdlib: false)
        assertHasDiagnostic("KSWIFTK-SEMA-0473", in: ctx)
    }

    /// KUU-4463: a caller type variable with a non-null bound (`T : Any`)
    /// satisfies the same bound on the callee — plain forwarding, generic
    /// return-type propagation, reified forwarding, and expected-type-driven
    /// member calls all resolve without KSWIFTK-SEMA-BOUND.
    @Test func typeVariableWithNonNullBoundSatisfiesCalleeBound() throws {
        let source = """
        class Box<out T>(val v: T?)
        fun <T : Any> g(): T? = null
        fun <T : Any> f(): T? = g()
        fun <T : Any> gBox(): Box<T?> = Box(null)
        fun <T : Any> fBox(): Box<T?> = gBox()

        inline fun <reified T : Any> gRei(): T? = null
        inline fun <reified T : Any> fRei(): T? = gRei()

        class Inner { fun <T : Any> getP(key: Int): T? = null }
        fun <T : Any> dflt(): T = null as T
        class Outer {
            val inner = Inner()
            fun <T : Any> getProperty(key: Int): T = inner.getP(key) ?: dflt()
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func explicitTypeArgumentsCanForwardNullableDependentUpperBounds() throws {
        // The reported failure occurs with the bundled stdlib loaded from its .kklib.
        TestStdlibCache.shared.prepare()
        let source = """
        class Serializer<T>(val value: T)

        fun <T : Any, E : T?> inner(x: E): Serializer<E> = Serializer(x)
        fun <T : Any, E : T?> outer(x: E): Serializer<E> = inner<T, E>(x)

        fun <T : Any, E : T> innerNonNull(x: E): Serializer<E> = Serializer(x)
        fun <T : Any, E : T> outerNonNull(x: E): Serializer<E> = innerNonNull<T, E>(x)

        fun <E : String?> innerString(x: E): Serializer<E> = Serializer(x)
        fun <E : String?> outerString(x: E): Serializer<E> = innerString<E>(x)
        """
        let ctx = try semaContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.options.stdlibLibraryPath != nil)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func declarationTypeArgumentUpperBoundsAreEnforced() throws {
        let source = """
        interface Marker
        interface Bounded<T : Marker>
        class Box<T>
        class Wrong : Bounded<Any>
        fun wrong(value: Bounded<Any>) {}
        fun projected(value: Bounded<out Any>) {}
        fun nested(value: Box<Bounded<Any>>) {}
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-BOUND", atLeast: true)], includeStdlib: false)
        let errors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-BOUND")
        #expect(errors.count == 4, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func declarationTypeArgumentUpperBoundsAcceptValidArguments() throws {
        let source = """
        interface Marker
        class Impl : Marker
        interface Bounded<T : Marker>
        class Box<T>
        class Good : Bounded<Impl>
        fun good(
            value: Bounded<Impl>,
            projected: Bounded<out Impl>,
            contravariant: Bounded<in Impl>,
            starred: Bounded<*>,
            nested: Box<Bounded<Impl>>
        ) {}
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func typeParameterArgumentsHonorNonNullUpperBounds() throws {
        let good = """
        interface RequiresAny<T : Any>
        interface Marker
        interface Second
        class Box<T>
        fun <T : Any> explicit(value: RequiresAny<T>) {}
        fun <T : Marker> nominalBound(value: RequiresAny<T>) {}
        fun <S : Any, T : S> dependent(value: RequiresAny<T>) {}
        fun <T> dnn(value: RequiresAny<T & Any>) {}
        fun <T> boxed(value: RequiresAny<Box<T>>) {}
        fun <T> intersection(value: RequiresAny<T>) where T : Marker, T : Second {}
        class Dependent<S : Any, T : S>(val value: RequiresAny<T>)
        class WhereOwner<T>(val value: RequiresAny<T>) where T : Marker
        typealias AnyBoundAlias<T> = RequiresAny<T>
        fun aliasValid(value: AnyBoundAlias<String>) {}
        fun <T> aliasDnn(value: AnyBoundAlias<T & Any>) {}
        """
        _ = try semaContext(from: good, includeStdlib: false)

        let bad = """
        interface RequiresAny<T : Any>
        fun <T> unbounded(value: RequiresAny<T>) {}
        fun <T : Any?> explicitlyNullable(value: RequiresAny<T>) {}
        fun <T : Any> nullableUse(value: RequiresAny<T?>) {}
        fun concrete(value: RequiresAny<String?>) {}
        class NullableDependent<S : Any?, T : S>(val value: RequiresAny<T>)
        class NullableWhere<T>(val value: RequiresAny<T>) where T : Marker?
        fun <T> nullableIntersection(value: RequiresAny<T>) where T : Marker?, T : Second? {}
        typealias AnyBoundAlias<T> = RequiresAny<T>
        fun <T> aliasInvalid(value: AnyBoundAlias<T>) {}
        fun concreteAliasInvalid(value: AnyBoundAlias<String?>) {}
        interface Marker
        interface Second
        """
        let ctx = try semaContext(
            from: bad,
            expecting: [.anySeverity("KSWIFTK-SEMA-BOUND", atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-BOUND").count == 9)
    }

    @Test func typeAliasUpperBoundArgumentsAreCheckedAfterExpansion() throws {
        let source = """
        interface Marker
        class Impl : Marker
        interface Bounded<T : Marker>
        class Box<T>
        typealias BadAlias = Bounded<Any>
        typealias ParamAlias<T> = Bounded<T>
        typealias BoxAlias<T> = Bounded<Box<T>>
        fun badAlias(value: ParamAlias<Any>) {}
        fun badBoxAlias(value: BoxAlias<Any>) {}
        fun badBoxBoxAlias(value: BoxAlias<Impl>) {}
        fun goodAlias(value: ParamAlias<Impl>) {}
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-BOUND", atLeast: true)], includeStdlib: false)
        let errors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-BOUND")
        #expect(errors.count == 4, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func recursiveTypeArgumentUpperBoundsUseInheritanceEdges() throws {
        let source = """
        interface Recursive<T : Recursive<T>>
        class Impl : Recursive<Impl>
        class Wrong : Recursive<Any>
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-BOUND", atLeast: true)], includeStdlib: false)
        let errors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-BOUND")
        #expect(errors.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
    }
}

/// `c(t)` on `c: F` where `F : (T) -> R` invokes the call through the type
/// parameter's unique function-typed upper bound, the same way a smart-cast
/// intersection invokes its structural conjunct (KUU-4087).
@Suite
struct TypeParameterFunctionBoundInvocationTests {
    @Test
    func whereClauseFunctionBoundIsInvocable() throws {
        let ctx = try semaContext(from: """
        fun <T, R, F> useFn(t: T, c: F): R where F : (T) -> R = c(t)
        fun inc(x: Int) = x + 1
        fun main() { println(useFn(2, ::inc)) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func inlineFunctionBoundIsInvocable() throws {
        let ctx = try semaContext(from: """
        fun <T, R, F : (T) -> R> applyBound(t: T, c: F): R = c(t)
        fun inc(x: Int) = x + 1
        fun main() { println(applyBound(2, ::inc)) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func combinedBoundInvokesThroughFunctionBound() throws {
        // assertk `having`/`prop` shape: the function-type bound keeps `c(t)`
        // resolvable even when `F` also carries a `KCallable<R>` bound.
        let ctx = try semaContext(from: """
        import kotlin.reflect.KCallable
        fun <T, R, F> having(t: T, callable: F): R where F : (T) -> R, F : KCallable<R> = callable(t)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func chainedTypeParameterBoundIsInvocable() throws {
        let ctx = try semaContext(from: """
        fun <T, R, G : (T) -> R, F : G> chained(t: T, c: F): R = c(t)
        fun inc(x: Int) = x + 1
        fun main() { println(chained(2, ::inc)) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func explicitInvokeThroughFunctionBound() throws {
        let ctx = try semaContext(from: """
        fun <T, R, F : (T) -> R> explicit(t: T, c: F): R = c.invoke(t)
        fun <T, R, F : ((T) -> R)?> safeCall(t: T, c: F): R? = c?.invoke(t)
        fun inc(x: Int) = x + 1
        fun main() {
            println(explicit(2, ::inc))
            println(safeCall(3, ::inc))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func memberPropertyWithFunctionBoundIsInvocable() throws {
        let ctx = try semaContext(from: """
        class Box<T, F : (T) -> T>(val t: T, val c: F) {
            fun go(): T = c(t)
            fun goExplicit(): T = c.invoke(t)
        }
        fun inc(x: Int) = x + 1
        fun main() {
            println(Box(9, ::inc).go())
            println(Box(9, ::inc).goExplicit())
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func callableValueShadowsFunctionForTrailingLambda() throws {
        // The bound-bound local also shadows a same-named function for a
        // trailing-lambda call: `it` must bind through the bound's parameter
        // type, not the shadowed `c(String)` signature.
        let ctx = try semaContext(from: """
        fun c(x: String) = "top-level $x"
        fun <F : ((Int) -> Int) -> Int> higherOrder(c: F): Int = c { it + 1 }
        fun twice(f: (Int) -> Int): Int = f(10) + f(20)
        fun main() { println(higherOrder(::twice)) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func callableValueShadowsInapplicableFunctionCandidate() throws {
        // The in-scope top-level `c(String)` fails for `c(t: T)`, but the
        // value parameter `c: F` is callable through its bound and must win
        // instead of surfacing the failed candidate's diagnostic.
        let ctx = try semaContext(from: """
        fun c(x: String) = "top-level $x"
        fun <T, R, F : (T) -> R> callIt(t: T, c: F): R = c(t)
        fun inc(x: Int) = x + 1
        fun main() { println(callIt(2, ::inc)) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        """
        fun <T, R, F> bad(t: T, c: F, s: String): R where F : (T) -> R = c(s)
        """,
        """
        fun <T, R, F : (T) -> R> badArity(t: T, c: F): R = c()
        """,
        """
        fun <T, R, F> noBound(t: T, c: F): R = c(t)
        """,
    ])
    func rejectsInvalidInvocationThroughBound(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected rejection: \(source)")
    }
}

@Suite
struct TypeArgumentSubstitutionLeanTests {
    @Test
    func threeParameterChainsMatchRecursiveProjectionSelection() throws {
        let types = TypeSystem()
        let validator = TypeArgumentBoundsValidator(symbols: SymbolTable(), types: types, diagnostics: DiagnosticEngine())
        let first = SymbolID(rawValue: 1)
        let second = SymbolID(rawValue: 2)
        let third = SymbolID(rawValue: 3)
        let parameterTypes = [first, second, third].map { types.make(.typeParam(TypeParamType(symbol: $0))) }
        let arguments: [TypeArg] = (parameterTypes + [types.stringType]).flatMap {
            [.invariant($0), .in($0), .out($0)]
        } + [.star]
        let replacements: [TypeArg?] = [nil] + arguments.map(Optional.some)

        for firstReplacement in replacements {
            for secondReplacement in replacements {
                for thirdReplacement in replacements {
                    var substitutions: [SymbolID: TypeArg] = [:]
                    substitutions[first] = firstReplacement
                    substitutions[second] = secondReplacement
                    substitutions[third] = thirdReplacement
                    for argument in arguments {
                        let expected = recursiveResolve(argument, substitutions: substitutions, types: types)
                        let actual = validator.resolve(argument, substitutions: substitutions)
                        try #require(actual == expected, "\(argument), \(substitutions)")
                    }
                }
            }
        }
    }

    @Test
    func revisitPreservesTheExactTypeAtTheStoppingPoint() {
        let types = TypeSystem()
        let validator = TypeArgumentBoundsValidator(symbols: SymbolTable(), types: types, diagnostics: DiagnosticEngine())
        let symbol = SymbolID(rawValue: 1)
        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        let nullable = types.make(.typeParam(TypeParamType(symbol: symbol, nullability: .nullable)))

        #expect(validator.resolve(.invariant(parameter), substitutions: [symbol: .out(nullable)]) == .out(nullable))
        #expect(validator.resolve(.in(parameter), substitutions: [symbol: .out(nullable)]) == .in(nullable))
    }

    @Test
    func substitutionStopsAtANominalTypeWithoutVisitingItsArguments() {
        let types = TypeSystem()
        let validator = TypeArgumentBoundsValidator(symbols: SymbolTable(), types: types, diagnostics: DiagnosticEngine())
        let outer = SymbolID(rawValue: 1)
        let nested = SymbolID(rawValue: 2)
        let parameter = types.make(.typeParam(TypeParamType(symbol: outer)))
        let nestedParameter = types.make(.typeParam(TypeParamType(symbol: nested)))
        let nominal = types.make(.classType(ClassType(
            classSymbol: SymbolID(rawValue: 3),
            args: [.invariant(nestedParameter)]
        )))

        let substitutions: [SymbolID: TypeArg] = [outer: .invariant(nominal), nested: .star]
        #expect(validator.resolve(.out(parameter), substitutions: substitutions) == .out(nominal))
    }

    private func recursiveResolve(
        _ argument: TypeArg,
        substitutions: [SymbolID: TypeArg],
        types: TypeSystem,
        seen: Set<SymbolID> = []
    ) -> TypeArg {
        let inner: TypeID
        switch argument {
        case let .invariant(type), let .in(type), let .out(type): inner = type
        case .star: return .star
        }
        guard case let .typeParam(parameter) = types.kind(of: inner),
              !seen.contains(parameter.symbol),
              let replacement = substitutions[parameter.symbol]
        else { return argument }

        let resolved = recursiveResolve(replacement, substitutions: substitutions, types: types, seen: seen.union([parameter.symbol]))
        switch (argument, resolved) {
        case (_, .star): return .star
        case (.invariant, _): return resolved
        case (.in, let .invariant(type)), (.in, let .in(type)), (.in, let .out(type)): return .in(type)
        case (.out, let .invariant(type)), (.out, let .in(type)), (.out, let .out(type)): return .out(type)
        case (.star, _): return .star
        }
    }
}
