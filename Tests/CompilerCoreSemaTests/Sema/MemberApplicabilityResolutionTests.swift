@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct MemberCandidateSelectionTests {}

#if canImport(Testing)
extension MemberCandidateSelectionTests {
    @Test
    func userDefinedMutableMapWithDefaultIsSelected() throws {
        let ctx = try semaContext(from: """
        package kotlin.collections
        interface Map<K, V>
        interface MutableMap<K, V> : Map<K, V>
        fun <K, V> Map<K, V>.withDefault(defaultValue: (K) -> V): Map<K, V> = this
        fun <K, V> MutableMap<K, V>.withDefault(defaultValue: (K) -> V): MutableMap<K, V> = this
        fun probe(map: MutableMap<String, Int>): MutableMap<String, Int> = map.withDefault { 0 }
        """, expecting: [], includeStdlib: false)
        let receiver = try selectedReceiverName("withDefault", in: ctx)
        #expect(receiver == "MutableMap")
        let binding = try selectedBinding("withDefault", in: ctx)
        let sema = try #require(ctx.sema)
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(binding.parameterMapping == [0: 0])
        #expect(binding.substitutedTypeArguments == [sema.types.stringType, sema.types.intType])
        #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "withDefault"])
    }

    @Test
    func mutableReceiverKeepsMapCandidateWhenNoMutableCandidateExists() throws {
        let ctx = try semaContext(from: """
        package kotlin.collections
        interface Map<K, V>
        interface MutableMap<K, V> : Map<K, V>
        fun <K, V> Map<K, V>.withDefault(defaultValue: (K) -> V): Map<K, V> = this
        fun probe(map: MutableMap<String, Int>): Map<String, Int> = map.withDefault { 0 }
        """, expecting: [], includeStdlib: false)
        #expect(try selectedReceiverName("withDefault", in: ctx) == "Map")
    }

    @Test
    func floatingRangeCoerceInSelectsUserExtensionWithoutRepeatingCandidate() throws {
        let ctx = try semaContext(from: """
        import kotlin.ranges.ClosedFloatingPointRange
        class UserBox<T>(val value: T)
        fun <T : Comparable<T>> UserBox<T>.coerceIn(range: ClosedFloatingPointRange<T>): UserBox<T> = this
        fun floatProbe(box: UserBox<Double>): UserBox<Double> = box.coerceIn(1.0..3.0)
        """, includeStdlib: true)
        let binding = try selectedBinding("coerceIn", in: ctx)
        let sema = try #require(ctx.sema)
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        let receiver = try #require(signature.receiverType)
        let (_, receiverSymbol) = try #require(resolveClassTypeSymbol(receiver, sema: sema))
        #expect(receiverSymbol.name == ctx.interner.intern("UserBox"))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(binding.parameterMapping == [0: 0])
        #expect(binding.substitutedTypeArguments == [sema.types.doubleType])
        #expect(signature.parameterTypes.count == 1)
    }

    @Test
    func nonFloatingArgumentRemovesFloatingRangeOverload() throws {
        let ctx = try semaContext(from: """
        import kotlin.ranges.ClosedFloatingPointRange
        class UserBox<T>(val value: T)
        fun <T : Comparable<T>> UserBox<T>.coerceIn(range: ClosedFloatingPointRange<T>): UserBox<T> = this
        fun <T> UserBox<T>.coerceIn(limit: Int): UserBox<T> = this
        fun probe(box: UserBox<Double>): UserBox<Double> = box.coerceIn(2)
        """, includeStdlib: true)
        let binding = try selectedBinding("coerceIn", in: ctx)
        let sema = try #require(ctx.sema)
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.parameterTypes == [sema.types.intType])
        #expect(binding.parameterMapping == [0: 0])
        #expect(binding.substitutedTypeArguments == [sema.types.doubleType])
    }

    private func selectedBinding(_ name: String, in ctx: CompilationContext) throws -> CallBinding {
        let ast = try #require(ctx.ast)
        let callID = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
            return ctx.interner.resolve(callee) == name
        })
        return try #require(ctx.sema?.bindings.callBinding(for: callID))
    }

    private func selectedReceiverName(_ name: String, in ctx: CompilationContext) throws -> String {
        let sema = try #require(ctx.sema)
        let binding = try selectedBinding(name, in: ctx)
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        let receiver = try #require(signature.receiverType)
        let (_, receiverSymbol) = try #require(resolveClassTypeSymbol(receiver, sema: sema))
        return ctx.interner.resolve(receiverSymbol.name)
    }
}
#endif

extension MemberCandidateSelectionTests {
    private var owner: UInt64 { 42 }

    @Test
    func noStdlibEnumValuesBindsThroughProductionSema() throws {
        let source = """
        enum class Direction { NORTH, SOUTH }
        fun probe() = Direction.values()
        """
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(context)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")

        let sema = try #require(context.sema)
        let directionName = context.interner.intern("Direction")
        let valuesName = context.interner.intern("values")
        let owner = try #require(sema.symbols.lookup(fqName: [directionName]))
        let valuesSymbol = try #require(sema.symbols.lookupAll(fqName: [directionName, valuesName]).first {
            sema.symbols.parentSymbol(for: $0) == owner
        })
        #expect(sema.symbols.functionSignature(for: valuesSymbol)?.receiverType == nil)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == valuesSymbol })
    }
}

@Suite
struct NominalInvokeApplicabilityTests {

    @Test
    func nominalInvokeQueryPreservesPriorityAndLaziness() {
        for member in LeanParser.NominalInvokeTierStatus.allCases {
            for dispatch in LeanParser.NominalInvokeTierStatus.allCases {
                for scoped in LeanParser.NominalInvokeTierStatus.allCases {
                    let statuses = [member, dispatch, scoped]
                    var visited: [UInt8] = []
                    let selected = LeanParser.selectNominalInvokeTier { tier in
                        visited.append(tier.rawValue)
                        return statuses[Int(tier.rawValue)]
                    }
                    let applicable = statuses.firstIndex(of: .applicable)
                    let expected = applicable ?? statuses.firstIndex(of: .inapplicable)
                    #expect(selected?.rawValue == expected.map(UInt8.init))
                    #expect(visited == Array(0...UInt8(applicable ?? 2)))
                }
            }
        }
    }

    @Test(arguments: [1, 2, 3])
    func bindsNominalPropertyInvokeUsingLambdaArity(_ arity: Int) throws {
        let call: String
        let resultType: String
        let invokeOwner: [String]
        switch arity {
        case 1:
            call = "fun check(holder: Holder): MemberResult = holder.action { it }"
            resultType = "MemberResult"
            invokeOwner = ["Action"]
        case 2:
            call = "fun check(holder: Holder): DispatchResult = holder.action { first, second -> first }"
            resultType = "DispatchResult"
            invokeOwner = ["Dispatcher"]
        default:
            call = "fun check(holder: Holder): ScopedResult = holder.action { first, second, third -> first }"
            resultType = "ScopedResult"
            invokeOwner = []
        }
        let ctx = try semaContext(from: """
        class MemberResult
        class DispatchResult
        class ScopedResult
        class Action {
            operator fun invoke(block: (Int) -> Int): MemberResult = MemberResult()
        }
        class Holder(val action: Action)
        operator fun Action.invoke(block: (Int, Int) -> Int): ScopedResult = ScopedResult()
        operator fun Action.invoke(block: (Int, Int, Int) -> Int): ScopedResult = ScopedResult()
        class Dispatcher {
            operator fun Action.invoke(block: (Int, Int) -> Int): DispatchResult = DispatchResult()
            \(arity < 3 ? call : "")
        }
        \(arity == 3 ? call : "")
        """, includeStdlib: false)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "action", in: ast, interner: ctx.interner)
        #expect(calls.count == 1)
        let id = try #require(calls.first)
        #expect(sema.bindings.invokeOperatorPropertyCalls[id] != nil)
        let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
        let chosenSymbol = try #require(sema.symbols.symbol(chosen))
        #expect(chosenSymbol.fqName.map(ctx.interner.resolve) == invokeOwner + ["invoke"])
        let type = try #require(sema.bindings.exprType(for: id))
        let resultSymbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(resultType)]))
        guard case let .classType(result) = sema.types.kind(of: type) else {
            Issue.record("Expected \(resultType) as the call result")
            return
        }
        #expect(result.classSymbol == resultSymbol)
    }
}

@Suite
struct CallInferenceDiagnosticsTests {}

extension CallInferenceDiagnosticsTests {

    @Test
    func constructorInferenceQueriesEvidenceLazilyAndStopsAtTheFirstFailure() {
        var trace: [String] = []
        let selection = LeanParser.firstConstructorInferenceDiagnostic(
            count: 8,
            facts: { index in
                trace.append("facts\(index)")
                return .init(
                    selfSubstitution: index != 0, capturedEnclosing: index == 1,
                    activeBuilderInference: index == 2, lexical: true
                )
            },
            evidence: { index in
                trace.append("evidence\(index)")
                return .init(expectedType: index == 3, explicitType: index == 4, argument: index == 5)
            }
        )
        #expect(selection == .parameter(6))
        #expect(trace == [
            "facts0", "facts1", "facts2", "facts3", "evidence3", "facts4", "evidence4",
            "facts5", "evidence5", "facts6", "evidence6",
        ])
    }

    @Test
    func constructorInferenceKeepsNestedQueriesSeparate() throws {
        let scan = try #require(ConstructorInferenceScan(resolve: LeanParser.resolveFeatureSymbol))
        var nested: ConstructorInferenceScan.Selection = .unavailable
        var trace: [String] = []
        let empty = scan.call(count: 0) { _, _ in
            Issue.record("Empty constructor queried a parameter")
            return 0
        }
        #expect(empty == .none)
        let outer = scan.call(count: 2) { kind, index in
            trace.append("outer\(kind.rawValue):\(index)")
            if kind == .facts { return index == 0 ? 9 : 1 }
            nested = scan.call(count: 1) { kind, index in
                trace.append("inner\(kind.rawValue):\(index)")
                return 0
            }
            return 4
        }
        #expect(outer == .parameter(1))
        #expect(nested == .none)
        #expect(trace == ["outer0:0", "outer1:0", "inner0:0", "outer0:1"])
    }

    @Test
    func constructorInferenceRejectsInvalidAndOverflowingIndices() {
        typealias Selection = ConstructorInferenceScan.Selection
        #expect(Selection(encoded: 0, count: 0) == .none)
        #expect(Selection(encoded: 1, count: 0) == .unavailable)
        #expect(Selection(encoded: 2, count: 2) == .parameter(1))
        #expect(Selection(encoded: 3, count: 2) == .unavailable)
        #expect(Selection(encoded: UInt64(Int.max), count: .max) == .parameter(Int.max - 1))
        #expect(Selection(encoded: UInt64(Int.max) + 1, count: .max) == .unavailable)
        #expect(Selection(encoded: .max, count: .max) == .unavailable)
    }

    @Test
    func semaPreservesLexicalEvidenceAndDiagnosticOrder() throws {
        let source = """
        class Box<T>(val consume: (T) -> Int) {
            fun byExpected(): Box<T> = Box { value -> 1 }
            fun byExplicit() { val box = Box<T> { value -> 2 } }
            fun byAnnotation() { val box = Box { value: T -> 3 } }
            fun byArgument() { val box = Box(consume) }
            fun missing() {
                val first = Box { value -> 4 }
                val second = Box { value -> 5 }
            }
        }
        """
        let message = "Cannot infer type argument from the call arguments and expected type; provide explicit type arguments or an explicit expected type."
        let ctx = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-INFER", containing: message, count: 2)],
            includeStdlib: false
        )
        let offsets = try ["Box { value -> 4 }", "Box { value -> 5 }"].map { call in
            let start = try #require(source.range(of: call)).lowerBound
            return source.utf8.distance(from: source.utf8.startIndex, to: start)
        }
        #expect(ctx.errorDiagnostics.compactMap { $0.primaryRange?.start.offset } == offsets)
    }
}

#if canImport(Testing)
extension CallInferenceDiagnosticsTests {
    @Test
    func reportsInferredIntersectionsInParameterOrderAtTheCall() throws {
        let call = "combine(First(), Second(), First(), Second(), First(), Second())"
        let source = """
        interface Marker
        interface Render
        class First : Marker, Render
        class Second : Marker, Render

        inline fun <reified Zulu, Middle, reified Alpha> combine(
            z1: Zulu, z2: Zulu, m1: Middle, m2: Middle, a1: Alpha, a2: Alpha
        ) {}
        fun <T> arrayOf(first: T, second: T) {}

        fun calls() {
            \(call)
            combine<Any, Any, Any>(First(), Second(), First(), Second(), First(), Second())
            arrayOf(First(), Second())
        }
        """
        let code = "KSWIFTK-SEMA-REIFIED"
        let context = try semaContext(from: source, expecting: [
            .error(code, containing: "reified type parameter 'Zulu'"),
            .error(code, containing: "reified type parameter 'Alpha'"),
        ], includeStdlib: false)

        let callInSource = try #require(source.range(of: call))
        let start = source[..<callInSource.lowerBound].utf8.count
        let end = source[..<callInSource.upperBound].utf8.count
        let diagnostics = context.errorDiagnostics
        #expect(diagnostics.map { $0.message.contains("reified type parameter 'Zulu'") } == [true, false])
        for diagnostic in diagnostics {
            let range = try #require(diagnostic.primaryRange)
            #expect(range.start.offset == start)
            #expect(range.end.offset == end)
        }
    }

    @Test(arguments: [
        ("*", "CapturedType(*)"),
        ("out Number", "CapturedType(out Number)"),
        ("in Int", "CapturedType(in Int)"),
    ])
    func projectedReceiverUsesCaptureDiagnostic(projection: String, capture: String) throws {
        _ = try semaContext(from: """
        import kotlin.reflect.KClass

        inline fun <reified T : Any> KClass<T>.reifiedRead(): Boolean = true
        fun call(receiver: KClass<\(projection)>): Boolean = receiver.reifiedRead()
        """, expecting: [
            .error("KSWIFTK-SEMA-REIFIED", containing: "Cannot use '\(capture)' as reified type parameter."),
        ], includeStdlib: false)
    }
}
#endif
