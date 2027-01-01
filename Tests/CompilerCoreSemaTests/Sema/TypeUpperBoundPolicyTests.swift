@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConflictingClassUpperBoundsTests {
    @Test
    func repeatedResolvedClassifiersAreDiagnosedBeforeCanonicalBoundDeduplication() throws {
        let ctx = try semaContext(from: """
        interface A
        interface B
        interface G<T>
        typealias AliasA = A
        fun <T> repeated(x: T): T where T: A, T: A = x
        fun <T> nullable(x: T): T where T: A, T: A? = x
        fun <T> alias(x: T): T where T: AliasA, T: A = x
        fun <T> arguments(x: T): T where T: G<Int>, T: G<String> = x
        fun <T> primitive(x: T): T where T: Int, T: Int? = x
        class RepeatedClass<T> where T: A, T: A
        interface RepeatedInterface<T> where T: A, T: A
        fun local(): Int {
            fun <T> repeat(x: T): T where T: A, T: A = x
            return 1
        }
        val <T> T.prop: T where T: A, T: A get() = this
        fun <T> distinct(x: T): T where T: A, T: B = x
        @Suppress("REPEATED_BOUND")
        fun <T> quiet(x: T): T where T: A, T: A = x
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-REPEATED-BOUND", severity: .error).count == 9)
    }


    @Test
    func reportsTheFirstIncomparablePairInDeclarationOrder() throws {
        let ctx = try semaContext(
            from: """
            interface Marker
            open class Base
            class Derived : Base()
            class Unrelated
            class Later

            fun <T> validate(value: T): T
                where T : Base, T : Marker, T : Derived, T : Unrelated, T : Later = value
            """,
            expecting: [.error("KSWIFTK-SEMA-0305", containing: "'Base' and 'Unrelated'")],
            includeStdlib: false
        )

        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0305", severity: .error).count == 1)
    }
}

@Suite
struct PrimitiveUpperBoundTests {
    @Test
    func declaredBoundsFollowCyclesAndDeduplicatePrimitiveResults() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let first = SymbolID(rawValue: 100)
        let second = SymbolID(rawValue: 101)
        let a = types.make(.typeParam(TypeParamType(symbol: first)))
        let b = types.make(.typeParam(TypeParamType(symbol: second)))
        symbols.setTypeParameterUpperBounds([b, types.doubleType], for: first)
        symbols.setTypeParameterUpperBounds([a, types.doubleType], for: second)

        #expect(resolvePrimitiveArithmeticUpperBound(of: a, types: types, symbols: symbols) == types.doubleType)
        #expect(resolvePrimitiveValueUpperBound(of: a, types: types, symbols: symbols) == types.doubleType)

        symbols.setTypeParameterUpperBounds([a, types.floatType], for: second)
        #expect(resolvePrimitiveArithmeticUpperBound(of: a, types: types, symbols: symbols) == nil)
        #expect(resolvePrimitiveValueUpperBound(of: a, types: types, symbols: symbols) == nil)
    }

    @Test
    func ambiguousIntersectionStillVisitsRemainingParametersBeforeItsSibling() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let symbol = SymbolID(rawValue: 100)
        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        symbols.setTypeParameterUpperBounds([types.floatType], for: symbol)

        let ambiguous = types.make(.intersection([types.longType, types.intType, parameter]))
        let parent = types.make(.intersection([ambiguous, parameter, types.doubleType]))
        #expect(resolvePrimitiveArithmeticUpperBound(of: parent, types: types, symbols: symbols) == types.doubleType)
        #expect(resolvePrimitiveValueUpperBound(of: parent, types: types, symbols: symbols) == types.doubleType)
    }

    @Test
    func captureUsesItsOwnUpperBoundAndPropagatesNullabilityByMode() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let symbol = SymbolID(rawValue: 100)
        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        symbols.setTypeParameterUpperBounds([types.intType], for: symbol)
        let capture = types.makeCapturedType(parameter: symbol, lower: types.nothingType, upper: types.doubleType)
        let root = types.make(.intersection([parameter, capture]))
        #expect(resolvePrimitiveArithmeticUpperBound(of: root, types: types, symbols: symbols) == nil)
        #expect(resolvePrimitiveValueUpperBound(of: root, types: types, symbols: symbols) == nil)

        let nullableCapture = types.makeNullable(capture)
        #expect(resolvePrimitiveArithmeticUpperBound(of: nullableCapture, types: types, symbols: symbols) == nil)
        #expect(resolvePrimitiveValueUpperBound(of: nullableCapture, types: types, symbols: symbols) == types.makeNullable(types.doubleType))

        let definite = types.make(.intersection([nullableCapture, types.anyType]))
        #expect(resolvePrimitiveArithmeticUpperBound(of: definite, types: types, symbols: symbols) == types.doubleType)
        #expect(resolvePrimitiveValueUpperBound(of: definite, types: types, symbols: symbols) == types.doubleType)
    }

    @Test
    func platformBoundsAndDefinitelyNonNullNormalizeAtTheCorrectLevel() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let symbol = SymbolID(rawValue: 100)
        let platformDouble = types.make(.primitive(.double, .platformType))
        let platformParameter = types.make(.typeParam(TypeParamType(symbol: symbol, nullability: .platformType)))
        symbols.setTypeParameterUpperBounds([platformDouble], for: symbol)
        #expect(resolvePrimitiveArithmeticUpperBound(of: platformParameter, types: types, symbols: symbols) == nil)
        #expect(resolvePrimitiveValueUpperBound(of: platformParameter, types: types, symbols: symbols) == platformDouble)

        let noMarker = types.make(.intersection([platformParameter, types.nullableAnyType]))
        #expect(resolvePrimitiveArithmeticUpperBound(of: noMarker, types: types, symbols: symbols) == nil)
        #expect(resolvePrimitiveValueUpperBound(of: noMarker, types: types, symbols: symbols) == platformDouble)

        let conflicting = types.make(.intersection([platformParameter, types.doubleType]))
        #expect(resolvePrimitiveArithmeticUpperBound(of: conflicting, types: types, symbols: symbols) == types.doubleType)
        #expect(resolvePrimitiveValueUpperBound(of: conflicting, types: types, symbols: symbols) == nil)

        let definite = types.make(.intersection([conflicting, types.anyType]))
        #expect(resolvePrimitiveArithmeticUpperBound(of: definite, types: types, symbols: symbols) == types.doubleType)
        #expect(resolvePrimitiveValueUpperBound(of: definite, types: types, symbols: symbols) == types.doubleType)
    }
}

@Suite
struct CapturedUpperBoundApproximationTests {
    @Test func composesPositionsAcrossTypeKinds() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 0)
        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        let unrelated = types.anyType

        func function(
            context: [TypeID] = [], receiver: TypeID? = nil, params: [TypeID] = [], result: TypeID
        ) -> TypeID {
            types.make(.functionType(FunctionType(
                contextReceivers: context, receiver: receiver, params: params, returnType: result
            )))
        }

        let input = function(params: [parameter], result: unrelated)
        let result = function(result: parameter)
        let doubleInput = function(params: [input], result: unrelated)
        let contextInput = function(context: [parameter], result: unrelated)
        let receiverInput = function(receiver: parameter, result: unrelated)
        let kClass = types.make(.kClassType(KClassType(argument: parameter)))
        let intersection = types.make(.intersection([result, doubleInput]))
        let mixedIntersection = types.make(.intersection([result, input]))

        for type in [parameter, result, doubleInput, intersection] {
            #expect(types.canApproximateCapturedUpperBound(in: type, parameter: symbol))
            #expect(!types.canApproximateCapturedUpperBound(in: type, parameter: symbol, position: .in))
        }
        for type in [input, contextInput, receiverInput] {
            #expect(!types.canApproximateCapturedUpperBound(in: type, parameter: symbol))
            #expect(types.canApproximateCapturedUpperBound(in: type, parameter: symbol, position: .in))
        }
        for type in [parameter, input, result, kClass] {
            #expect(!types.canApproximateCapturedUpperBound(in: type, parameter: symbol, position: .invariant))
        }
        #expect(!types.canApproximateCapturedUpperBound(in: kClass, parameter: symbol))
        #expect(!types.canApproximateCapturedUpperBound(in: mixedIntersection, parameter: symbol))
    }

    @Test func capturedTypeTraversalCoversEachExistingChildPosition() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 90)
        let plainParameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        let captured = types.make(.typeParam(TypeParamType(
            symbol: symbol, nullability: .nullable,
            capture: CapturedTypeBounds(identity: 0, lower: types.nothingType, upper: types.stringType)
        )))
        let nullableString = types.makeNullable(types.stringType)
        #expect(types.containsCapturedTypes(captured))
        #expect(!types.containsCapturedTypes(plainParameter))
        #expect(!types.containsCapturedTypes(types.stringType))
        #expect(types.capturedReadableUpperBound(of: captured) == nullableString)
        #expect(types.approximatingCapturedTypes(in: captured) == nullableString)
        #expect(types.capturedReadableUpperBound(of: plainParameter) == plainParameter)
        #expect(types.approximatingCapturedTypes(in: plainParameter) == plainParameter)
        #expect(types.capturedReadableUpperBound(of: types.stringType) == types.stringType)

        func nominal(own: [TypeArg] = [], enclosing: [TypeArg] = []) -> TypeID {
            types.make(.classType(ClassType(classSymbol: SymbolID(rawValue: 91), args: own, enclosingTypeArgs: enclosing)))
        }
        let projectedCaptures: [TypeArg] = [.invariant(captured), .in(captured), .out(captured)]
        for projection in projectedCaptures {
            #expect(types.containsCapturedTypes(nominal(own: [.star, projection])))
            #expect(types.containsCapturedTypes(nominal(own: [.star], enclosing: [projection])))
        }
        #expect(!types.containsCapturedTypes(nominal(own: [.star], enclosing: [.invariant(plainParameter)])))
        func function(
            context: [TypeID] = [], receiver: TypeID? = nil, params: [TypeID] = [],
            result: TypeID? = nil, thrown: [TypeID] = []
        ) -> TypeID {
            types.make(.functionType(FunctionType(
                contextReceivers: context, receiver: receiver, params: params,
                returnType: result ?? types.unitType, throws: thrown
            )))
        }
        for type in [
            function(context: [captured]), function(params: [types.intType, captured]),
            function(receiver: captured), function(result: captured),
            types.makeKClassType(argument: captured),
            types.make(.intersection([types.intType, function(result: captured)])),
        ] {
            #expect(types.containsCapturedTypes(type))
        }
        #expect(!types.containsCapturedTypes(function(context: [plainParameter], params: [types.stringType])))
        // Throws were never part of this walk; preserve that boundary.
        #expect(!types.containsCapturedTypes(function(thrown: [captured])))
    }

    @Test func invalidProjectionOnlyBlocksItsContainingType() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 0)
        let nominal = SymbolID(rawValue: 1)
        types.setNominalTypeParameterVariances([.out, .out], for: nominal)

        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        let other = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 2))))
        let captured = types.make(.typeParam(TypeParamType(
            symbol: symbol,
            capture: CapturedTypeBounds(identity: 0, lower: types.nothingType, upper: parameter)
        )))
        func nominalType(_ first: TypeArg, _ second: TypeArg) -> TypeID {
            types.make(.classType(ClassType(classSymbol: nominal, args: [first, second])))
        }

        let invalidWithoutParameter = nominalType(.in(other), .star)
        let valid = nominalType(.invariant(parameter), .star)
        let invalidBesideParameter = nominalType(.in(other), .invariant(parameter))
        let invalidContainsParameter = nominalType(.in(parameter), .star)
        let nestedInvalidWithoutParameter = nominalType(.invariant(invalidWithoutParameter), .out(parameter))
        let capturedBesideInvalid = nominalType(.in(other), .invariant(captured))

        for type in [valid, invalidWithoutParameter, nestedInvalidWithoutParameter, capturedBesideInvalid] {
            #expect(types.canApproximateCapturedUpperBound(in: type, parameter: symbol))
        }
        for type in [invalidBesideParameter, invalidContainsParameter] {
            #expect(!types.canApproximateCapturedUpperBound(in: type, parameter: symbol))
        }
    }
}

@Suite
struct NullableBoundInferenceProjectionTests {
    private let declarations = """
    fun fail(): Nothing = fail()
    class Box<T>(val value: T)
    fun <U : Any> required(x: U?): U = x ?: fail()
    fun <U> unconstrained(x: U?): Box<U> = Box(x!!)
    fun <U : Any> constrained(x: U?): Box<U> = Box(required(x))
    """

    @Test(arguments: [
        "fun <T> probe(x: T?): T = required(x)",
        "fun <T> probe(x: T?): T = required<T & Any>(x)",
        "fun <T> probe(x: T?): Box<T & Any> = constrained(x)",
        "fun <T> probe(x: T?): Box<T> = unconstrained(x)",
        "fun <T : Any> probe(x: T?): T = required(x)",
        "fun <T : CharSequence?> probe(x: T?): T = required(x)",
        "fun <T> probe(x: T?): Box<T> { val y = unconstrained(x); return y }",
    ])
    func acceptsBoundedProjectionAndPreservesUnconstrainedInference(source: String) throws {
        let ctx = try semaContext(from: declarations + "\n" + source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun <T> probe(x: T): Any = x",
        "fun <T> probe(x: T?): Box<T> = constrained(x)",
        "fun <T> probe(x: T?): T = required<T>(x)",
        "fun <T> probe(x: T?): Int = required(x)",
        "fun <T> probe(x: T?): Box<T & Any> { val y = unconstrained(x); return y }",
        "fun <T> probe(x: T): Box<T & Any> { val y = unconstrained(x); return y }",
    ])
    func rejectsWrongBoundInvariantAndUnconstrainedProjection(source: String) throws {
        let ctx = try semaContext(from: declarations + "\n" + source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BoundedTypeParameterReceiverExtensionTests {
    private let hierarchy = """
    open class Base<E>
    open class Sub<E> : Base<E>()
    """

    @Test
    func genericSupertypeExtensionsAcceptBoundedTypeParameterReceivers() throws {
        let source = """
        \(hierarchy)
        fun <E> Base<E>.noArg(): Int = 1
        fun <E> Base<E>.both(): Int = 1
        fun <E> Sub<E>.both(): String = ""
        fun <T : Sub<Int>> direct(xs: T) { val r: Int = xs.noArg() }
        fun <T : Sub<Int>?> smartCast(xs: T) { if (xs != null) { val r: Int = xs.noArg() } }
        fun <T : Sub<Int>> moreSpecific(xs: T) { val r: String = xs.both() }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: [
        "fun Base<Int>.rejected(): Int = 1",
        "class Holder<E>\nfun <E> Base<Holder<E>>.rejected(): Int = 1",
    ])
    func mismatchedTypeArgumentsStayRejected(declaration: String) throws {
        let source = """
        \(hierarchy)
        \(declaration)
        fun <T : Sub<String>> use(xs: T) { xs.rejected() }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try? runSema(ctx)
            #expect(ctx.diagnostics.hasError)
        }
    }
}
#endif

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
