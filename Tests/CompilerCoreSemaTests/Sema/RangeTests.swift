@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct RangeArtifactExactContainsTests {
    @Test(arguments: [false, true])
    func exactPrimitiveContainsResolvesOnBothStdlibSurfaces(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let artifactPath = useArtifact ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let source = """
        fun intRange(range: IntRange, value: Int): Boolean = range.contains(value)
        fun uintRange(range: UIntRange, value: UInt): Boolean = range.contains(value)
        fun ulongRange(range: ULongRange, value: ULong): Boolean = range.contains(value)
        """

        let ctx = try semaContext(from: [source], includeStdlib: !useArtifact, stdlibLibraryPath: artifactPath, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let expectedOwners = Set(["IntRange", "UIntRange", "ULongRange"])
        var resolvedOwners: Set<String> = []

        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  ctx.interner.resolve(symbol.name) == "contains"
            else { continue }

            let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
            let receiverType = try #require(signature.receiverType)
            guard case let .classType(receiver) = sema.types.kind(of: receiverType),
                  let owner = sema.symbols.symbol(receiver.classSymbol),
                  let ownerName = owner.fqName.map(ctx.interner.resolve).last
            else {
                Issue.record("Expected a concrete range receiver for contains")
                continue
            }
            #expect(expectedOwners.contains(ownerName), "Unexpected contains receiver: \(ownerName)")
            #expect(signature.classTypeParameterCount == 0)
            #expect(signature.typeParameterSymbols.isEmpty)
            resolvedOwners.insert(ownerName)
        }

        #expect(resolvedOwners == expectedOwners, "Resolved range owners: \(resolvedOwners)")
    }
}

@Suite
struct RangeForEachNonLocalReturnTests {
    @Test
    func rangeAndProgressionForEachAllowNonLocalReturn() throws {
        let source = try diffCaseSource("int_range_foreach_non_local_return.kt", file: #filePath)
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct RangeGenericArgumentInferenceTests {
    @Test func literalsAndInferredLocalsSatisfyIntersectionBounds() throws {
        let ctx = try semaContext(from: """
        fun <R> acceptInt(range: R): Boolean where R : ClosedRange<Int>, R : Iterable<Int> = true
        fun <R> acceptLong(range: R): Boolean where R : ClosedRange<Long>, R : Iterable<Long> = true
        fun <R> acceptChar(range: R): Boolean where R : ClosedRange<Char>, R : Iterable<Char> = true
        fun <R> acceptUInt(range: R): Boolean where R : ClosedRange<UInt>, R : Iterable<UInt> = true
        fun <R> acceptULong(range: R): Boolean where R : ClosedRange<ULong>, R : Iterable<ULong> = true
        class Acceptor {
            fun <R> acceptMember(range: R): Boolean where R : ClosedRange<Int>, R : Iterable<Int> = true
        }
        fun test() {
            acceptInt(1..10)
            val range = 1..10
            acceptInt(range)
            acceptInt(range = 1..10)
            acceptInt<IntRange>(1..10)
            acceptLong(1L..10L)
            acceptChar('a'..'z')
            acceptUInt(1u..10u)
            acceptULong(1uL..10uL)
            Acceptor().acceptMember(1..10)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let expectedTypes = [
            "acceptInt": "IntRange", "acceptLong": "LongRange", "acceptChar": "CharRange",
            "acceptUInt": "UIntRange", "acceptULong": "ULongRange", "acceptMember": "IntRange"
        ]
        var calls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  let expectedName = expectedTypes[ctx.interner.resolve(symbol.name)]
            else { continue }
            let argumentType = try #require(binding.substitutedTypeArguments.first)
            guard case let .classType(classType) = sema.types.kind(of: argumentType) else {
                Issue.record("Expected nominal range argument, got \(sema.types.renderType(argumentType))")
                continue
            }
            #expect(sema.symbols.symbol(classType.classSymbol)?.name == ctx.interner.intern(expectedName))
            calls += 1
        }
        #expect(calls == 9)
    }

    @Test func unboundedInferenceAndOverloadsUseRangeInsteadOfScalar() throws {
        let ctx = try semaContext(from: """
        fun <T> identity(value: T): T = value
        fun choose(value: Int): String = "scalar"
        fun <R> choose(value: R): String where R : ClosedRange<Int>, R : Iterable<Int> = "range"
        fun withLambda(range: Int, block: (String) -> Unit) {}
        fun <R> withLambda(range: R, block: (Int) -> Unit) where R : ClosedRange<Int>, R : Iterable<Int> {}
        fun test() {
            val range: IntRange = identity(1..3)
            choose(1..3)
            withLambda(1..3) { it + 1 }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  ["choose", "withLambda"].contains(ctx.interner.resolve(symbol.name))
            else { continue }
            #expect(sema.symbols.functionSignature(for: symbol.id)?.typeParameterSymbols.count == 1)
        }
    }

    @Test func conditionalRangesUseNestedSealedConstructorParameterType() throws {
        let ctx = try semaContext(from: """
        class Solver {
            private sealed class Rule(val target: String) {
                companion object {
                    fun of(test: Char, amount: Int): Rule = RangeCheck('x',
                        if (test == '<') (1..<amount) else (amount + 1..4000),
                        if (test == '<') (amount..4000) else (1..amount), "A")

                    fun literal(): Rule = RangeCheck('x', 1..9, 10..4000, "A")
                }

                class RangeCheck(
                    val category: Char,
                    val range: IntRange,
                    val antiRange: IntRange,
                    target: String
                ) : Rule(target)
            }

            fun less(): String = Rule.of('<', 10).target
            fun greater(): String = Rule.of('>', 10).target
            fun literal(): String = Rule.literal().target
        }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        func isUserExpr(_ id: ExprID) -> Bool {
            guard let range = ast.arena.exprRange(id) else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user
        }
        let conditionalExpressions = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserExpr(id), case .ifExpr = ast.arena.expr(id) else { return nil }
            return id
        }
        #expect(conditionalExpressions.count == 2)
        #expect(conditionalExpressions.allSatisfy { sema.bindings.isRangeExpr($0) })

        let constructorCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserExpr(id), case let .call(calleeID, _, _, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(calleeID),
                  name == ctx.interner.intern("RangeCheck")
            else {
                return nil
            }
            return id
        }
        #expect(constructorCalls.count == 2)
        for call in constructorCalls {
            guard let binding = sema.bindings.callBinding(for: call) else {
                Issue.record("RangeCheck constructor call should resolve")
                continue
            }
            #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
        }
    }

    @Test(arguments: [
        "fun <R> accept(range: R) where R : ClosedRange<Long>, R : Iterable<Long> {}\nfun test() { accept(1..3) }",
        "fun accept(value: Int) {}\nfun test() { accept(1..3) }",
        "fun <R> accept(range: R) where R : ClosedRange<Int>, R : Iterable<Int> {}\nfun test() { accept(3) }",
        "fun <R> accept(range: R) where R : ClosedRange<Int>, R : Iterable<Int> {}\nfun test() { accept(3 downTo 1) }",
        "fun <R> accept(range: R) where R : ClosedRange<Int>, R : Iterable<Int> {}\nfun test() { val p = 1..3 step 2; accept(p) }",
        "fun <R> accept(range: R) where R : ClosedRange<Int>, R : Iterable<Int> {}\nfun test(range: IntRange?) { accept(range) }"
    ])
    func incompatibleBoundsAndScalarArgumentsRemainRejected(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }
}

@Suite
struct RangeIsCheckTests {
    @Test func rangeMarkersAvoidFalseAlwaysFalseDiagnostics() throws {
        let ctx = try semaContext(from: """
        fun ranges() {
            val ints = 1..5
            val longs = 1L..5L
            val chars = 'a'..'z'
            ints is IntRange
            ints is IntProgression
            ints is ClosedRange<*>
            ints is OpenEndRange<*>
            ints is Iterable<*>
            longs is LongRange
            longs is LongProgression
            chars is CharRange
            chars is CharProgression
            val doubles = 1.0..5.0
            doubles is ClosedFloatingPointRange<*>
            doubles is ClosedRange<*>
            doubles is Iterable<*>
        }
        fun unrelatedTargets(value: Int) {
            value is IntRange
            val ints = 1..5
            ints is LongRange
            ints is List<*>
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0415", atLeast: true)], includeStdlib: true)

        let alwaysFalseDiagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0415")
        #expect(alwaysFalseDiagnostics.count == 4, "Expected incompatible final and mismatched-range checks to be rejected: \(alwaysFalseDiagnostics)")
    }
}

@Suite
struct RangeJoinToStringPairCaptureTests {
    /// KUU-1871: a captured Pair.first is a String result for the range's
    /// source-backed Iterable.joinToString transform.
    @Test
    func capturedPairFirstSatisfiesRangeJoinToStringTransform() throws {
        let ctx = try semaContext(from: """
        class Solver {
            fun join(input: Pair<String, List<Int>>): Pair<String, List<Int>> =
                (0..4).joinToString("?") { input.first } to (0..4).flatMap { input.second }
        }
        fun main() { println(Solver().join("abc" to listOf(1, 2))) }
        """, includeStdlib: true)

        let userFiles = ctx.sourceManager.fileIDs().filter {
            ctx.sourceManager.origin(of: $0) == .user
        }
        let userErrors = ctx.diagnostics.diagnostics.filter { diagnostic in
            diagnostic.severity == .error
                && diagnostic.primaryRange.map { userFiles.contains($0.start.file) } == true
        }
        let ast = try #require(ctx.ast)
        let retainsPairShapeAndFlatMap = ast.arena.exprs.indices.contains { index in
            let id = ExprID(rawValue: Int32(index))
            guard ast.arena.isInfixCall(id),
                  case let .memberCall(joinedExpr, name, _, args, _) = ast.arena.expr(id),
                  ctx.interner.resolve(name) == "to",
                  case let .memberCall(_, joinName, _, _, _) = ast.arena.expr(joinedExpr),
                  ctx.interner.resolve(joinName) == "joinToString",
                  args.count == 1,
                  case let .memberCall(_, flatMapName, _, _, _) = ast.arena.expr(args[0].expr)
            else { return false }
            return ctx.interner.resolve(flatMapName) == "flatMap"
        }
        #expect(retainsPairShapeAndFlatMap, "The parsed Pair expression must retain both calls and infix 'to'.")
        #expect(userErrors.isEmpty, "Unexpected user-source diagnostics: \(userErrors)")
    }
}

@Suite
struct RangeNothingOperandTests {
    @Test
    func controlFlowExpressionsResolveRangeOverloadsFromTheirPeerOperand() throws {
        let ctx = try semaContext(from: """
        fun continueReceiver() {
            for (i in 0..1) {
                for (j in continue downTo 1) {}
            }
        }

        fun continueArgument() {
            for (i in 0..1) {
                for (j in 1 downTo continue) {}
            }
        }

        fun breakReceiver() {
            for (i in 0..1) {
                for (j in break downTo 1) {}
            }
        }

        fun breakArgument() {
            for (i in 0..1) {
                for (j in 1 downTo break) {}
            }
        }

        fun returnArgument() {
            val range = 1 downTo return
        }

        fun returnRangeToReceiver() {
            val range = return..1
        }

        fun returnRangeToArgument() {
            val range = 1..return
        }

        fun returnRangeUntilReceiver() {
            val range = return..<1
        }

        fun returnRangeUntilArgument() {
            val range = 1..<return
        }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map { "\($0.code): \($0.message)" })")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let rangeExpressions = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .binary(op, lhs, rhs, _) = ast.arena.expr(id),
                  [.rangeTo, .rangeUntil, .downTo].contains(op),
                  sema.bindings.exprType(for: lhs) == sema.types.nothingType
                    || sema.bindings.exprType(for: rhs) == sema.types.nothingType
            else {
                return nil
            }
            return id
        }
        #expect(rangeExpressions.count == 9)
        #expect(rangeExpressions.allSatisfy { sema.bindings.callBinding(for: $0) != nil })
    }
}

@Suite
struct RangeUserExtensionResolutionTests {
    @Test func heterogeneousPrimitiveRangeToExtensionsResolveForOperatorsAndCalls() throws {
        TestStdlibCache.shared.prepare()
        let stdlibPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let source = """
        operator fun Int.rangeTo(right: String): String = right
        operator fun Long.rangeTo(right: Double): Double = right
        operator fun String.rangeTo(right: Int): Int = right

        fun test() {
            val intOperator: String = 1.."a"
            val intCall: String = 1.rangeTo("a")
            val longOperator: Double = 1L..2.0
            val longCall: Double = 1L.rangeTo(2.0)
            val stringOperator: Int = "a"..1
            val stringCall: Int = "a".rangeTo(1)
        }
        """

        let ctx = try semaContext(from: [source], includeStdlib: false, stdlibLibraryPath: stdlibPath, allowDefaultStdlibLibrary: false)
        let errors = ctx.errorDiagnostics.map { "\($0.code): \($0.message)" }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var resolvedHeterogeneousCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  ctx.interner.resolve(symbol.name) == "rangeTo",
                  let signature = sema.symbols.functionSignature(for: binding.chosenCallee),
                  let receiver = signature.receiverType,
                  signature.parameterTypes.count == 1
            else {
                continue
            }
            let isExpectedHeterogeneousPair = (receiver == sema.types.intType && signature.parameterTypes[0] == sema.types.stringType)
                || (receiver == sema.types.longType && signature.parameterTypes[0] == sema.types.doubleType)
                || (receiver == sema.types.stringType && signature.parameterTypes[0] == sema.types.intType)
            if isExpectedHeterogeneousPair {
                #expect(!symbol.flags.contains(.synthetic))
                resolvedHeterogeneousCalls += 1
            }
        }
        #expect(resolvedHeterogeneousCalls == 6)
    }

    @Test func inferredAndLiteralReceiversResolveUserExtensions() throws {
        let ctx = try semaContext(from: """
        fun IntRange.onRange() = "int"
        fun LongRange.onRange() = "long"
        fun CharRange.onRange() = "char"
        fun <T> Iterable<T>.genExt() = "gen"
        fun Int.scalarOrRange() = "scalar"
        fun IntRange.scalarOrRange() = "range"
        fun test() {
            val ints = 1..3
            val longs = 1L..3L
            val chars = 'a'..'c'
            ints.onRange()
            longs.onRange()
            chars.onRange()
            ints.genExt()
            longs.genExt()
            chars.genExt()
            (1..3).genExt()
            (1L..3L).genExt()
            ('a'..'c').genExt()
            val typed: IntRange = 1..3
            typed.genExt()
            ints.scalarOrRange()
            1.scalarOrRange()
        }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics.map { "\($0.code): \($0.message)" }
        #expect(errors.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var calls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  ["onRange", "genExt", "scalarOrRange"].contains(ctx.interner.resolve(symbol.name))
            else { continue }
            #expect(!symbol.flags.contains(.synthetic))
            if symbol.name == ctx.interner.intern("genExt") {
                #expect(binding.substitutedTypeArguments.count == 1)
                let elementType = try #require(binding.substitutedTypeArguments.first)
                #expect([sema.types.intType, sema.types.longType, sema.types.charType].contains(elementType))
            }
            calls += 1
        }
        #expect(calls == 12)
    }

    @Test(arguments: [
        "fun LongRange.onlyLong() {}\nfun test() { (1..3).onlyLong() }",
        "fun Iterable<String>.onlyStrings() {}\nfun test() { (1..3).onlyStrings() }",
        "fun IntRange.onlyRange() {}\nfun test() { 1.onlyRange() }",
        "fun IntRange.onlyRange() {}\nfun test() { (1.0..3.0).onlyRange() }",
        "fun IntRange.onlyRange() {}\nfun test(range: IntRange?) { range.onlyRange() }"
    ])
    func incompatibleReceiversRemainRejected(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func inferredRangeResolvesImportedIterableAsFlow() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.asFlow
        import kotlinx.coroutines.flow.Flow
        fun test() {
            val ints = 1..3
            val inferred: Flow<Int> = ints.asFlow()
            val literal: Flow<Int> = (1..3).asFlow()
        }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics.map { "\($0.code): \($0.message)" }
        #expect(errors.isEmpty)
    }
}

@Suite
struct RangeConcreteMembershipOwnerTests {
    @Test
    func ordinaryMembershipOwnerAndExtensionControls() throws {
        let source = """
        private operator fun IntRange.contains(marker: Long): Boolean = false
        private fun IntRange.contains(marker: Int): Boolean = false
        fun literal(value: Int): Boolean = (1..10).contains(value)
        fun typed(r: IntRange, value: Int): Boolean = r.contains(value)
        fun named(r: IntRange, value: Int): Boolean = r.contains(value = value)
        fun safe(r: IntRange?, value: Int): Boolean? = r?.contains(value)
        fun operatorIn(r: IntRange, value: Int): Boolean = value in r
        fun operatorNotIn(r: IntRange, value: Int): Boolean = value !in r
        fun crossWidth(r: IntRange, value: Long): Boolean = r.contains(value)
        fun lexicalNamed(r: IntRange, value: Int): Boolean = r.contains(marker = value)
        fun lexicalWideNamed(r: IntRange, value: Long): Boolean = r.contains(marker = value)
        fun nullable(r: IntRange, value: Int?): Boolean = r.contains(value)
        fun nullLiteral(r: IntRange): Boolean = r.contains(null)
        fun longRange(r: LongRange, value: Long): Boolean = r.contains(value)
        fun ulongRange(r: ULongRange, value: ULong): Boolean = r.contains(value)
        fun uintRange(r: UIntRange, value: UInt): Boolean = r.contains(value)
        fun charRange(r: CharRange, value: Char): Boolean = r.contains(value)
        fun invalid(r: IntRange, value: String): Boolean = r.contains(value)
        """
        let ctx = try semaContext(from: [source], expecting: [.error(count: 1)], includeStdlib: true, stdlibLibraryPath: nil, allowDefaultStdlibLibrary: false)
        #expect(ctx.errorDiagnostics.count == 1)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var rows: [(Int, String)] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  ctx.interner.resolve(symbol.name) == "contains"
            else { continue }
            let fq = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
            #expect(sema.symbols.isSourceBackedSymbol(symbol.id))
            #expect(binding.parameterMapping == [0: 0])
            #expect(signature.returnType == sema.types.booleanType)
            if case .safeMemberCall = ast.arena.expr(id) {
                #expect(sema.bindings.exprType(for: id) == sema.types.makeNullable(sema.types.booleanType))
            } else {
                #expect(sema.bindings.exprType(for: id) == sema.types.booleanType)
            }
            let parameter = try #require(signature.parameterTypes.first)
            let type = sema.types.renderType(parameter)
            rows.append((range.start.offset, fq + ":" + type))
        }
        let actual = rows.sorted { $0.0 < $1.0 }.map { $0.1 }
        let expected = Array(repeating: "kotlin.ranges.IntRange.contains:Int", count: 6) + [
            "contains:Long", "contains:Int", "contains:Long",
            "kotlin.ranges.contains:Int?", "kotlin.ranges.contains:Int?",
            "kotlin.ranges.LongRange.contains:Long", "kotlin.ranges.ULongRange.contains:ULong",
            // UIntRange does not yet have a concrete contains declaration.
            "kotlin.ranges.contains:UInt", "kotlin.ranges.CharRange.contains:Char",
        ]
        #expect(actual == expected)
    }
}
