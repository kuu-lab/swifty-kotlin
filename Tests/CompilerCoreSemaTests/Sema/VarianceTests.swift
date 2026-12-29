@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct VarianceCheckTests {
    @Test
    func projectedWriteViolationKeepsFirstParameterAndGroupedArgumentChecks() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 80)
        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        let nullable = types.makeNullable(parameter)
        let signature = FunctionSignature(parameterTypes: [parameter, nullable, parameter], returnType: types.unitType)
        let forbidden: Set<SymbolID> = [symbol]
        #expect(types.checkVarianceViolationInParameters(signature: signature, writeForbiddenSymbols: forbidden) == 0)
        let arguments = [types.nothingType, types.nullableNothingType, types.nothingType, types.stringType]
        let mapping = [2: 0, 0: 0, 1: 1, 3: 2]
        #expect(types.checkVarianceViolationInParameters(
            signature: signature, writeForbiddenSymbols: forbidden,
            argumentTypes: arguments, parameterMapping: mapping
        ) == 2)
        let allBottoms = [types.nothingType, types.nullableNothingType, types.nothingType, types.nothingType]
        #expect(types.checkVarianceViolationInParameters(
            signature: signature, writeForbiddenSymbols: forbidden,
            argumentTypes: allBottoms, parameterMapping: mapping
        ) == nil)
        // An invalid argument index is not an exemption, even alongside
        // a valid nullable-Nothing argument in the same parameter bucket.
        #expect(types.checkVarianceViolationInParameters(
            signature: signature, writeForbiddenSymbols: forbidden,
            argumentTypes: allBottoms, parameterMapping: [2: 0, 0: 0, 1: 1, -1: 1, 3: 2]
        ) == 1)
        #expect(types.checkVarianceViolationInParameters(
            signature: signature, writeForbiddenSymbols: forbidden,
            argumentTypes: allBottoms, parameterMapping: [2: 0, 0: 0, 1: 1, 99: 2, 3: 2]
        ) == 2)
        // Invalid parameter indices are never selected by the original scan.
        #expect(types.checkVarianceViolationInParameters(
            signature: signature, writeForbiddenSymbols: forbidden,
            argumentTypes: allBottoms, parameterMapping: [2: 0, 0: 0, 1: 1, 3: 2, -1: -1, 99: 99]
        ) == nil)
        #expect(types.checkVarianceViolationInParameters(
            signature: signature, writeForbiddenSymbols: forbidden, nullableWriteSymbols: forbidden,
            argumentTypes: [types.nullableNothingType, types.nullableNothingType, types.nullableNothingType],
            parameterMapping: [0: 0, 1: 1, 2: 2]
        ) == nil)
        let unsafeFirst = FunctionSignature(
            parameterTypes: [parameter, nullable, parameter], returnType: types.unitType,
            valueParameterUnsafeVarianceTypeParameterSymbols: [forbidden, [], []]
        )
        #expect(types.checkVarianceViolationInParameters(
            signature: unsafeFirst, writeForbiddenSymbols: forbidden
        ) == 1)
        let short = FunctionSignature(parameterTypes: [parameter, nullable], returnType: types.unitType)
        #expect(types.checkVarianceViolationInParameters(
            signature: short, writeForbiddenSymbols: forbidden,
            argumentTypes: allBottoms, parameterMapping: [0: 0, 1: 1]
        ) == nil)
    }

    @Test
    func continuationGetterComposesDeclarationSiteContravariance() throws {
        let source = """
        import kotlin.coroutines.Continuation
        abstract class Task<in T> {
            abstract val delegate: Continuation<T>
        }
        """
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [source], includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func projectionSubstitutionsAndStarCapturesPreserveEffectiveUpperBounds() throws {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let interner = StringInterner()
        types.symbolTable = symbols
        let ownerName = interner.intern("Owner")
        let owner = symbols.define(kind: .class, name: ownerName, fqName: [ownerName], declSite: nil, visibility: .public)
        let parameters = ["A", "B", "C", "D"].map { name in
            let id = interner.intern(name)
            return symbols.define(
                kind: .typeParameter, name: id, fqName: [ownerName, id], declSite: nil, visibility: .public
            )
        }
        types.setNominalTypeParameterSymbols(parameters, for: owner)
        let multipleBounds = [types.stringType, types.intType]
        symbols.setTypeParameterUpperBounds([types.stringType], for: parameters[2])
        symbols.setTypeParameterUpperBounds(multipleBounds, for: parameters[3])
        let signature = FunctionSignature(
            parameterTypes: [], returnType: types.unitType, typeParameterSymbols: parameters
        )
        let variables = types.makeTypeVarBySymbol(parameters)
        let first = try #require(variables[parameters[0]])
        let second = try #require(variables[parameters[1]])
        let third = try #require(variables[parameters[2]])
        let fourth = try #require(variables[parameters[3]])
        func receiver(_ arguments: [TypeArg]) -> TypeID {
            types.make(.classType(ClassType(classSymbol: owner, args: arguments)))
        }
        let intersection = types.make(.intersection(multipleBounds))
        let fullArguments: [TypeArg] = [.invariant(types.booleanType), .out(types.intType), .in(types.longType), .star]
        let full = try #require(types.buildVarianceProjectionSubstitutions(
            receiverType: receiver(fullArguments), signature: signature, symbols: symbols
        ))
        #expect(full.covariantSubstitution == [
            first: types.booleanType, second: types.intType, third: types.stringType, fourth: intersection,
        ])
        #expect(full.writeForbiddenSymbols == Set([parameters[1], parameters[3]]))
        let short = try #require(types.buildVarianceProjectionSubstitutions(
            receiverType: receiver([.star]), signature: signature, symbols: symbols
        ))
        #expect(short.covariantSubstitution == [first: types.nullableAnyType])
        #expect(short.writeForbiddenSymbols == Set([parameters[0]]))
        let extra = try #require(types.buildVarianceProjectionSubstitutions(
            receiverType: receiver(fullArguments + [.out(types.longType)]), signature: signature, symbols: symbols
        ))
        #expect(extra.covariantSubstitution == full.covariantSubstitution)
        #expect(extra.writeForbiddenSymbols == full.writeForbiddenSymbols)

        let before = types.captureAllocationCount
        #expect(types.capturedTypeForStarProjection(parameter: parameters[0], ownerTypeParameters: parameters) == types.nullableAnyType)
        #expect(types.captureAllocationCount == before)
        let single = types.capturedTypeForStarProjection(parameter: parameters[2], ownerTypeParameters: parameters)
        let multiple = types.capturedTypeForStarProjection(parameter: parameters[3], ownerTypeParameters: parameters)
        guard case let .typeParam(singleParameter) = types.kind(of: single),
              case let .typeParam(multipleParameter) = types.kind(of: multiple)
        else {
            Issue.record("Expected concrete upper bounds to produce captures")
            return
        }
        #expect(singleParameter.capture?.upper == types.stringType)
        #expect(multipleParameter.capture?.upper == intersection)
        #expect(types.captureAllocationCount == before + 2)
    }

    @Test
    func resultCovarianceComposesInCoroutineMemberSignatures() throws {
        let source = """
        interface Producer<out T> {
            val result: Result<T>
        }
        interface Consumer<in T> {
            fun resumeWith(result: Result<T>)
        }
        """
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [source], includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func producerScopeContravarianceComposesWithChannelGetter() throws {
        let source = """
        import kotlinx.coroutines.channels.ProducerScope
        import kotlinx.coroutines.channels.SendChannel

        interface ProducingTask<in E> {
            val scope: ProducerScope<E>
        }

        fun narrowProducer(scope: ProducerScope<Any>): ProducerScope<String> = scope
        fun channelFrom(scope: ProducerScope<String>): SendChannel<String> = scope.channel
        """
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [source], includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let producerScope = try #require(sema.symbols.allSymbols().first {
            $0.fqName.map(ctx.interner.resolve).joined(separator: ".") == "kotlinx.coroutines.channels.ProducerScope"
        })
        #expect(sema.types.nominalTypeParameterVariances(for: producerScope.id) == [.in])
    }

    @Test(arguments: [
        ("in", "val value: Sink<T>", 0),
        ("out", "val value: Source<T>", 0),
        ("in", "val value: Source<Sink<T>>", 0),
        ("out", "val value: Sink<Sink<T>>", 0),
        ("out", "fun accept(value: Sink<T>)", 0),
        ("in", "fun accept(value: Source<T>)", 0),
        ("out", "val value: Cell<out T>", 0),
        ("in", "val value: Cell<in T>", 0),
        ("in", "val value: Sink<in T>", 0),
        ("out", "val value: Source<out T>", 0),
        ("out", "val value: Source<*>", 0),
        ("out", "val value: Source<() -> T>", 0),
        ("in", "val value: Source<(T) -> Int>", 0),
        ("out", "val value: Sink<T>", 1),
        ("in", "val value: Source<T>", 1),
        ("in", "val value: Sink<Sink<T>>", 1),
        ("out", "fun accept(value: Source<T>)", 1),
        ("out", "val value: Cell<T>", 1),
        ("in", "val value: Cell<T>", 1),
        ("out", "val value: Cell<Sink<T>>", 1),
        ("in", "val value: Cell<Source<T>>", 1),
        ("out", "val value: Source<Cell<T>>", 1),
        ("out", "val value: Cell<Source<out T>>", 1),
        ("in", "val value: Cell<Sink<in T>>", 1),
        ("out", "val value: Cell<() -> T>", 1),
        ("out", "var value: Source<T>", 1),
        ("in", "var value: Sink<T>", 1),
    ])
    func nestedNominalVariance(variance: String, member: String, expectedViolations: Int) throws {
        let source = """
        interface Source<out E>
        interface Sink<in E>
        interface Cell<E>
        interface Subject<\(variance) T> {
            \(member)
        }
        """
        let ctx = try semaContext(from: [source], expecting: expectedViolations == 0 ? [] : [.anySeverity("KSWIFTK-SEMA-VARIANCE", atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == expectedViolations, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-VARIANCE" })
    }

    @Test
    func nominalResolutionUsesImportsAndEnclosingDeclaration() throws {
        let sources = [
            """
            package producers
            interface Channel<out E>
            """,
            """
            package consumers
            interface Channel<in E>
            """,
            """
            package app
            import consumers.Channel
            import producers.Channel as Producer
            interface Input<in T> {
                val channel: Channel<T>
                fun accept(value: Producer<T>)
            }
            class Outer {
                interface Channel<in E>
                interface Nested<in T> {
                    val channel: Channel<T>
                }
            }
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        ("in", "Sink<Source<E>>", 0),
        ("out", "Sink<Sink<E>>", 0),
        ("in", "(E) -> Int", 0),
        ("in", "E.() -> Int", 0),
        ("out", "E.() -> Int", 1),
        ("out", "() -> E", 0),
        ("out", "Cell<out E>", 0),
        ("in", "Cell<in E>", 0),
        ("out", "Source<Int>", 0),
        ("out", "Source<*>", 0),
        ("in", "Source<Int>", 0),
        ("in", "Sink<Sink<E>>", 1),
        ("out", "Sink<Source<E>>", 1),
        ("out", "Cell<E>", 1),
        ("in", "Cell<E>", 1),
        ("out", "(E) -> E", 1),
    ])
    func typeAliasVariance(variance: String, underlying: String, expectedViolations: Int) throws {
        let source = """
        interface Source<out E>
        interface Sink<in E>
        interface Cell<E>
        typealias Alias<E> = \(underlying)
        interface Subject<\(variance) T> {
            val value: Alias<T>
        }
        """
        let ctx = try semaContext(from: [source], expecting: expectedViolations == 0 ? [] : [.anySeverity("KSWIFTK-SEMA-VARIANCE", atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == expectedViolations, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-VARIANCE" })
    }

    @Test(arguments: [
        ("out", "Sink<T>", 1),
        ("out", "Cell<T>", 1),
        ("out", "Source<T>", 0),
        ("in", "Source<T>", 1),
        ("in", "Cell<T>", 1),
        ("in", "Sink<T>", 0),
        ("out", "Sink<Source<T>>", 1),
        ("out", "Sink<Sink<T>>", 0),
        ("in", "Sink<Sink<T>>", 1),
        ("in", "Sink<Source<T>>", 0),
        ("out", "Source<T>, Marker", 0),
        ("out", "Source<Sink<T>>", 1),
        ("in", "Source<Sink<T>>", 0),
    ])
    func supertypeVariance(variance: String, supertype: String, expectedViolations: Int) throws {
        let source = """
        interface Source<out E>
        interface Sink<in E>
        interface Cell<E>
        interface Marker
        interface Subject<\(variance) T> : \(supertype)
        abstract class SubjectClass<\(variance) T> : \(supertype)
        """
        let ctx = try semaContext(from: [source], expecting: expectedViolations == 0 ? [] : [.anySeverity("KSWIFTK-SEMA-VARIANCE", atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == expectedViolations * 2, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-VARIANCE" })
    }

    @Test(arguments: [
        ("out", "Sink<T>", 1),
        ("out", "Cell<T>", 1),
        ("out", "Source<T>", 0),
        ("in", "Sink<T>", 0),
        ("in", "Source<T>", 1),
    ])
    func typeParameterBoundVariance(variance: String, bound: String, expectedViolations: Int) throws {
        let source = """
        interface Source<out E>
        interface Sink<in E>
        interface Cell<E>
        class Subject<\(variance) T : \(bound)>
        """
        let ctx = try semaContext(from: [source], expecting: expectedViolations == 0 ? [] : [.anySeverity("KSWIFTK-SEMA-VARIANCE", atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == expectedViolations, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-VARIANCE" })
    }

    @Test
    func innerClassSupertypeUsesOuterVariance() throws {
        let source = """
        interface Sink<in E> { fun consume(value: E) }
        abstract class Outer<out T> {
            inner class Inner : Sink<T> {
                override fun consume(value: T) {}
            }
        }
        """
        let ctx = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-VARIANCE", atLeast: true)], includeStdlib: false)
        // `Sink<T>` in the supertype and `T` in the consume() parameter are
        // both `in` positions for `out T` — two violations, matching kotlinc.
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 2, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-VARIANCE" })
    }

    @Test
    func unsafeVarianceAnnotationAllowsContravariantUseInCovariantType() throws {
        let source = """
        package sample

        class Box<out T> {
            fun accept(value: @UnsafeVariance T): T = value
        }
        """

        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [source], includeStdlib: true, allowDefaultStdlibLibrary: true)
        assertNoDiagnostic("KSWIFTK-SEMA-VARIANCE", in: ctx)
    }

    @Test
    func unsafeVarianceOnSupertypeArgumentPreservesUnannotatedCheck() throws {
        let source = """
        interface Cell<T>
        abstract class ReadOnly<out T> : Cell<@UnsafeVariance T>
        abstract class Invalid<out T> : Cell<T>
        """

        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: [source],
            expecting: [.anySeverity("KSWIFTK-SEMA-VARIANCE", atLeast: true)],
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )

        let errors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-VARIANCE")
        #expect(errors.count == 1, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        ("in", "fun leak() = item", 1),
        ("in", "val value get() = item", 1),
        ("in", "var x = item", 1),
        ("in", "fun take() = box", 1),
        ("out", "fun leak() = item", 0),
        ("out", "val value get() = item", 0),
        ("out", "fun take() = box", 0),
        ("out", "fun takeSink() = sink", 1),
        ("in", "fun takeSink() = sink", 0),
        ("in", "private fun leak() = item", 0),
        ("in", "private val value get() = item", 0),
        ("in", "fun <T> echo(x: T) = x", 0),
        ("in", "fun <T> leak() = item", 1),
        ("out", "var x = item", 1),
    ])
    func inferredMemberTypeVariance(variance: String, member: String, expectedViolations: Int) throws {
        let source = """
        interface Box<out E>
        interface Sink<in E>
        class Subject<\(variance) T>(
            private val item: T,
            private val box: Box<T>,
            private val sink: Sink<T>
        ) {
            \(member)
        }
        """
        let ctx = try semaContext(from: [source], expecting: expectedViolations == 0 ? [] : [.anySeverity("KSWIFTK-SEMA-VARIANCE", atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == expectedViolations, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-VARIANCE" })
    }

    @Test
    func inferredMemberTypesRejectOutPositionUseOfContravariantParameter() throws {
        let source = """
        class Sink<in T>(private val item: T) {
            fun leak() = item
            val value get() = item
        }
        class Producer<out R, out P>(private val callback: R.(P) -> Int) {
            fun explicitCallback(): R.(P) -> Int = callback
            fun inferredCallback() = callback
        }
        """
        let ctx = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-VARIANCE", atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 6, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-VARIANCE" })
        #expect(errors.filter { $0.message == "Type parameter R is declared as 'out' but occurs in 'in' position" }.count == 2)
        #expect(errors.filter { $0.message == "Type parameter P is declared as 'out' but occurs in 'in' position" }.count == 2)
    }

    @Test
    func localFunctionsAreNotCheckedAsMembers() throws {
        let source = """
        class Sink<in T>(private val item: T) {
            fun report() {
                fun local() = item
                local()
            }
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func innerClassInferredMemberUsesOuterVariance() throws {
        let source = """
        class Outer<in T>(private val item: T) {
            inner class Inner {
                fun leak() = this@Outer.item
            }
        }
        """
        let ctx = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-VARIANCE", atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-VARIANCE" })
    }

    // kotlin.UnsafeVariance targets AnnotationTarget.TYPE in Kotlin 2.3.10, so
    // placing it on a value parameter is rejected with an annotation-target
    // error and the variance violation is reported unsuppressed — matching
    // kotlinc, which emits both diagnostics for the same source.
    @Test
    func unsafeVarianceOnValueParameterIsRejected() throws {
        let source = """
        package sample

        class Box<out T> {
            fun accept(@UnsafeVariance value: T): T = value
        }
        """

        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: [source],
            expecting: [
                .error("KSWIFTK-SEMA-ANNOTATION-TARGET", atLeast: true),
                .error("KSWIFTK-SEMA-VARIANCE", atLeast: true),
            ],
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )

        let targetErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET"
        }
        #expect(targetErrors.count == 1, "\(ctx.diagnostics.diagnostics)")
        let varianceErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-VARIANCE"
        }
        #expect(varianceErrors.count == 1, "\(ctx.diagnostics.diagnostics)")
    }
}

