@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// KUU-2029: expected result types must constrain listOf's arguments rather
/// than replace the inferred result without checking the source declaration.
@Suite
struct ListOfExpectedTypeTests {
    private let invalidSources = [
        "fun bad(): List<String> = listOf(1)",
        "fun bad(): List<String> = listOf(1, 2)",
        "fun bad() { val xs: List<String> = listOf(1) }",
        "fun take(xs: List<String>) {}\nfun bad() { take(listOf(1)) }",
        "fun bad(): List<String> = listOf(null)",
        "fun bad(): List<String> = listOf<Int>(1)",
        "fun bad(): List<String> = listOf<Int>()",
        "fun bad(): List<Int> = listOf<Int>(\"x\")",
        "fun bad(xs: Array<Int>): List<String> = listOf(*xs)",
        "fun bad(xs: Array<Int>): List<String> = listOf(\"x\", *xs)",
        "fun bad(): MutableList<String> = listOf(\"x\")",
        "class Box<T>\nfun bad(): Box<String> = listOf(\"x\")",
        "fun bad(): List<Byte> = listOf(128)",
        "fun bad(): List<Byte> = listOf(1L)",
        "fun bad(x: Int): List<Long> = listOf(x)",
        "fun bad(): List<Double> = listOf(1)",
        "fun bad(): Collection<String> = listOf(1)",
        "fun bad(x: Int): Iterable<Long> = listOf(x)",
    ]

    @Test
    func rejectsIncompatibleInput() throws {
        var source = ""
        var ranges: [Range<Int>] = []
        for (index, input) in invalidSources.enumerated() {
            let start = source.utf8.count
            source += input.replacingOccurrences(of: "bad", with: "bad\(index)")
                .replacingOccurrences(of: "take", with: "take\(index)") + "\n"
            ranges.append(start..<source.utf8.count)
        }
        let ctx = try semaContext(from: source, expecting: [.error(count: invalidSources.count, atLeast: true)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        for (input, range) in zip(invalidSources, ranges) {
            #expect(errors.contains {
                ($0.code.hasPrefix("KSWIFTK-TYPE-") || $0.code == "KSWIFTK-SEMA-0002"
                    || ["KSWIFTK-SEMA-0468", "KSWIFTK-SEMA-0469", "KSWIFTK-SEMA-0470", "KSWIFTK-SEMA-0473"].contains($0.code))
                    && $0.primaryRange.map { range.contains($0.start.offset) } == true
            }, "Expected type/overload mismatch for \(input): \(errors)")
        }
    }

    private let validSources = [
        "fun good(): List<String> = listOf(\"x\")",
        "fun good(): List<String> = listOf(\"x\", \"y\")",
        "fun good(): List<String> = listOf()",
        "fun good(): List<String> = listOf<String>()",
        "fun good(): List<String> = emptyList()",
        "fun good(): List<String?> = listOf(null, \"x\")",
        "fun good(): List<Any> = listOf<String>(\"x\")",
        "fun good(): List<Number> = listOf(1, 2)",
        "fun good(): List<Long> = listOf(1, -2)",
        "fun good(): List<Byte> = listOf(1, -2)",
        "fun good(): List<Short> = listOf(1, -2)",
        "fun good(): List<ULong> = listOf(1u, 2u)",
        "fun good(): List<Long> = listOf<Long>(1)",
        "fun good(): List<out Long> = listOf(1)",
        "fun good(): Collection<Long> = listOf(1)",
        "fun good(): Iterable<Byte> = listOf(1)",
        "fun good(): Collection<String> = listOf()",
        "fun good(xs: Array<String>): List<Array<String>> = listOf(element = xs)",
        "fun good(xs: Array<String>): List<String> = listOf(*xs)",
        "fun good(xs: Array<String>): List<String> = listOf(\"x\", *xs)",
        "fun good(xs: Array<String>): List<Any> = listOf<Any>(*xs)",
        "fun good(xs: Array<String>): List<String> = listOf(elements = xs)",
        "fun good(): List<String> = listOf(element = \"x\")",
        "fun <T> good(x: T): List<T> = listOf(x)",
        "fun good(): List<*> = listOf(1)",
        "fun good(): List<(Int) -> Int> = listOf({ it + 1 }, { it * 2 })",
        "fun take(xs: List<String>) {}\nfun good() { take(listOf(\"x\")) }",
    ]

    @Test
    func acceptsCompatibleInput() throws {
        let source = validSources.enumerated().map { index, input in
            input.replacingOccurrences(of: "good", with: "good\(index)")
                .replacingOccurrences(of: "take", with: "take\(index)")
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(source): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func explicitTypeArgumentPreservesCallResultAndBinding() throws {
        let ctx = try semaContext(from: "fun good(): List<Any> = listOf<String>(\"x\")", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.indices.compactMap { rawID -> ExprID? in
            let id = ExprID(rawValue: Int32(rawID))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .call(callee, _, _, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  name == ctx.interner.intern("listOf")
            else { return nil }
            return id
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.substitutedTypeArguments == [sema.types.stringType])
        let result = try #require(sema.bindings.exprTypes[call])
        guard case let .classType(classType) = sema.types.kind(of: result) else {
            Issue.record("Expected List<String> result")
            return
        }
        #expect(classType.args == [.invariant(sema.types.stringType)])
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.valueParameterIsVararg == [false])
        #expect(binding.parameterMapping == [0: 0])
    }

    @Test
    func namedVarargExpandsArrayWhileNamedElementPreservesIt() throws {
        let ctx = try kirContext(from: """
        fun spread(xs: Array<String>): List<String> = listOf(*xs)
        fun named(xs: Array<String>): List<String> = listOf(elements = xs)
        fun scalar(xs: Array<String>): List<Array<String>> = listOf(element = xs)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ListReduceApplicabilityTests {
    private static func reduceCalls(in ast: ASTModule, interner: StringInterner, userFileID: FileID) -> [ExprID] {
        ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            let callee: InternedString? = switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _): name
            default: nil
            }
            guard let callee, interner.resolve(callee) == "reduce",
                  ast.arena.exprRange(id)?.start.file == userFileID
            else {
                return nil
            }
            return id
        }
    }

    private static let declarations = """
    package fixture
    open class Base
    class Leaf : Base()
    fun Base.combine(other: Base): Base = this
    """

    @Test
    func distinctAccumulatorAndElementTypesBindCanonicalDeclaration() throws {
        let ctx = try semaContext(from: Self.declarations + """

        fun inferred(values: List<Leaf>): Base = values.reduce<Base, Leaf> { acc, item -> item.combine(acc) }
        fun explicit(values: List<Leaf>): Base = values.reduce<Base, Leaf> { acc: Base, item: Leaf -> item.combine(acc) }
        fun iterable(values: Iterable<Leaf>): Base = values.reduce<Base, Leaf> { acc, item -> item.combine(acc) }
        fun direct(item: Leaf, acc: Base): Base = item.combine(acc)
        fun homogeneous(values: List<Leaf>): Leaf = values.reduce<Leaf, Leaf> { _, item -> item }
        fun unannotated(values: List<Leaf>): Leaf = values.reduce { _, item -> item }
        fun implicit(values: List<Leaf>): Base = values.reduce { acc: Base, item: Leaf -> item.combine(acc) }
        fun mutable(values: MutableList<Leaf>): Base = values.reduce<Base, Leaf> { acc, item -> item.combine(acc) }
        fun nullable(values: List<Leaf>?): Base? = values?.reduce<Base, Leaf> { acc, item -> item.combine(acc) }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFileID = try #require(ctx.sourceManager.fileIDs().first {
            ctx.sourceManager.origin(of: $0) == .user
        })
        let calls = Self.reduceCalls(in: ast, interner: ctx.interner, userFileID: userFileID)
        #expect(calls.count == 8)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.typeParameterSymbols.count == 2)
            let receiver = try #require(signature.receiverType)
            guard case let .classType(type) = sema.types.kind(of: receiver) else {
                Issue.record("Expected the canonical Iterable receiver")
                continue
            }
            let symbol = try #require(sema.symbols.symbol(type.classSymbol))
            #expect(symbol.fqName.map(ctx.interner.resolve).joined(separator: ".") == "kotlin.collections.Iterable")
        }
    }

    @Test(arguments: [
        "fun result(values: List<Leaf>): Leaf = values.reduce<Leaf> { _, item -> item }",
        "fun result(values: List<Leaf>): Leaf = values.reduce<Leaf, Leaf, Leaf> { _, item -> item }",
        "class Foreign; fun result(values: List<Foreign>): Base = values.reduce<Base, Foreign> { acc, _ -> acc }",
        "class Foreign; fun result(values: Iterable<Foreign>): Base = values.reduce<Base, Foreign> { acc, _ -> acc }",
        "fun result(values: List<Leaf>): Leaf = values.reduce()",
        "fun result(values: List<Leaf>): Leaf = values.reduce({ a: Leaf, b: Leaf -> b }, { a: Leaf, b: Leaf -> b })",
        "fun result(values: List<Leaf>): Leaf = values.reduce<Leaf, Leaf>(missing = { a: Leaf, b: Leaf -> b })",
        "fun result(values: List<Leaf>): Leaf = values.reduce<Leaf, Leaf> { acc, item -> Base() }",
        "fun result(values: List<Leaf>): Base = values.reduce { acc, item -> item.combine(acc) }",
        "fun result(values: List<Leaf>): Leaf = values.reduce(*{ _, item -> item })",
    ])
    func invalidCallsAreRejected(source: String) throws {
        let ctx = try semaContext(from: Self.declarations + "\n" + source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && ($0.code.hasPrefix("KSWIFTK-SEMA-") || $0.code.hasPrefix("KSWIFTK-TYPE-"))
        }, "Expected reduce applicability rejection: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func unrelatedZeroArgumentExtensionPreservesDefaultLambdaContext() throws {
        let ctx = try semaContext(from: """
        package fixture
        fun List<Int>.reduce(): String = "user"
        fun result(values: List<Int>): Int = values.reduce { acc, item -> acc + item }
        fun Sequence<Int>.reduce(label: String, action: (Int) -> String): String = action(label.length)
        fun lexicalreduce(values: Sequence<Int>): String = values.reduce("local") { it.toString() }
        fun List<Int>.reduceOrNull(label: String, action: (Int) -> String): String = action(label.length)
        fun lexicalreduceOrNull(values: List<Int>): String = values.reduceOrNull("local") { it.toString() }
        fun Sequence<Int>.reduceIndexed(label: String, action: (Int) -> String): String = action(label.length)
        fun lexicalreduceIndexed(values: Sequence<Int>): String = values.reduceIndexed("local") { it.toString() }
        fun List<Int>.reduceIndexedOrNull(label: String, action: (Int) -> String): String = action(label.length)
        fun lexicalreduceIndexedOrNull(values: List<Int>): String = values.reduceIndexedOrNull("local") { it.toString() }
        fun invalidreduce(values: Set<Int>) = values.reduce("wrong") { value: Int -> value }
        fun invalidreduceOrNull(values: Set<Int>) = values.reduceOrNull("wrong") { value: Int -> value }
        fun invalidreduceIndexed(values: Set<Int>) = values.reduceIndexed("wrong") { value: Int -> value }
        fun invalidreduceIndexedOrNull(values: Set<Int>) = values.reduceIndexedOrNull("wrong") { value: Int -> value }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFileID = try #require(ctx.sourceManager.fileIDs().first {
            ctx.sourceManager.origin(of: $0) == .user
        })
        let calls = Self.reduceCalls(in: ast, interner: ctx.interner, userFileID: userFileID)
        #expect(calls.count == 3)
        let call = try #require(calls.first { sema.bindings.exprType(for: $0) == sema.types.intType })
        let binding = try #require(sema.bindings.callBinding(for: call))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.typeParameterSymbols.count == 2)
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        var invalidRanges: [SourceRange] = []
        for member in ["reduce", "reduceOrNull", "reduceIndexed", "reduceIndexedOrNull"] {
            let lexicalCalls = memberCallExprIDs(named: member, in: ast, interner: ctx.interner)
                .filter { ast.arena.exprRange($0)?.start.file == userFileID && sema.bindings.exprType(for: $0) == sema.types.stringType }
            #expect(lexicalCalls.count == 1)
            let lexicalCall = try #require(lexicalCalls.first)
            let lexicalBinding = try #require(sema.bindings.callBinding(for: lexicalCall))
            let lexicalSymbol = try #require(sema.symbols.symbol(lexicalBinding.chosenCallee))
            #expect(lexicalSymbol.fqName.map(ctx.interner.resolve) == ["fixture", member])
            #expect(lexicalBinding.parameterMapping == [0: 0, 1: 1])
            let invalidCalls = memberCallExprIDs(named: member, in: ast, interner: ctx.interner)
                .filter { ast.arena.exprRange($0)?.start.file == userFileID && $0 != call && $0 != lexicalCall }
            #expect(invalidCalls.count == 1)
            let invalidCall = try #require(invalidCalls.first)
            let range = try #require(ast.arena.exprRange(invalidCall))
            let diagnostics = ctx.errorDiagnostics.filter { $0.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true }
            #expect(diagnostics.contains { ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0480"].contains($0.code) })
            invalidRanges.append(range)
        }
        #expect(ctx.errorDiagnostics.allSatisfy { diagnostic in
            diagnostic.primaryRange.map { range in invalidRanges.contains { $0.contains(SourceRange(start: range.start, end: range.start)) } } == true
        })
    }

    @Test
    func userExtensionWithOneTypeParameterRemainsApplicable() throws {
        let ctx = try semaContext(from: """
        package fixture
        fun <T> List<T>.reduce(operation: (T, T) -> T): T = this[0]
        fun result(values: List<Int>): Int = values.reduce<Int> { acc, item -> acc + item }
        fun implicit(values: List<Int>): Int = values.reduce { acc, item -> acc + item }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFileID = try #require(ctx.sourceManager.fileIDs().first {
            ctx.sourceManager.origin(of: $0) == .user
        })
        let calls = Self.reduceCalls(in: ast, interner: ctx.interner, userFileID: userFileID)
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.sourceFileID(for: binding.chosenCallee) == userFileID)
        }
    }

    @Test
    func inaccessibleUserExtensionDoesNotBypassTypeArity() throws {
        let ctx = try semaContext(from: [
            "package fixture; private fun <T> List<T>.reduce(operation: (T, T) -> T): T = this[0]",
            "package fixture; fun result(values: List<Int>): Int = values.reduce<Int> { acc, item -> acc + item }",
        ], expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }
}

/// KUU-1358: the `sumOf` selector overloads mirror upstream with only
/// Int/Long/Double/UInt/ULong selector return types. A selector returning any
/// other type (Float, String, Any, ...) has no viable overload and upstream
/// rejects the call; it used to silently arity-match the first (Int)
/// List.sumOf overload, which accumulated the boxed selector result as Int
/// bits and printed garbage.
@Suite
struct ListSumOfSelectorTypeTests {
    @Test
    func unsupportedSumOfSelectorsOnListProduceDiagnostics() throws {
        let source = """
        fun main() {
            println(listOf(1, 2).sumOf { it.toFloat() })
            println(mutableListOf(1, 2).sumOf { it.toFloat() })
            val values: List<Int> = listOf(1, 2)
            println(values.sumOf { it.toString() })
            val selector: (Int) -> Float = { it.toFloat() }
            println(values.sumOf(selector))
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)

        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0024")
        #expect(
            diagnostics.count == 4,
            "Expected one unresolved sumOf diagnostic per unsupported selector, got \(ctx.diagnostics.diagnostics)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "sumOf", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 4, "Expected four user sumOf calls, got \(calls)")
        #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0) == nil })
    }

    @Test
    func supportedSumOfSelectorsOnListKeepSourceBindings() throws {
        let source = """
        fun Collection<Int>.sumOf(marker: Int, action: (Int) -> String): String = action(marker)
        fun ownSumOf(values: Collection<Int>): String = values.sumOf(2) { it.toString() }
        fun badEmpty(badValues: Collection<Int>) = badValues.sumOf()
        fun badMany(badValues: Collection<Int>) = badValues.sumOf(1, 2, 3)
        fun MutableSet<Int>.sumOf(marker: Int, action: (Int) -> String): String = action(marker)
        fun ownMutableSumOf(mutableValues: MutableSet<Int>): String = mutableValues.sumOf(2) { it.toString() }
        fun contextualMutableSumOf(contextualValues: MutableSet<Int>): Int = contextualValues.sumOf { it }
        fun badMutableEmpty(badValues: MutableSet<Int>) = badValues.sumOf()
        fun badMutableMany(badValues: MutableSet<Int>) = badValues.sumOf(1, 2, 3)
        fun MutableCollection<Int>.sumOf(marker: Int, action: (Int) -> String): String = action(marker)
        fun ownMutableCollectionSumOf(mutableCollectionValues: MutableCollection<Int>): String = mutableCollectionValues.sumOf(2) { it.toString() }
        fun contextualMutableCollectionSumOf(contextualValues: MutableCollection<Int>): Int = contextualValues.sumOf { it }
        fun badMutableCollectionEmpty(badValues: MutableCollection<Int>) = badValues.sumOf()
        fun badMutableCollectionMany(badValues: MutableCollection<Int>) = badValues.sumOf(1, 2, 3)
        fun main() {
            println(listOf(1, 2, 3).sumOf { it })
            println(listOf(1, 2, 3).sumOf { it.toUInt() })
            println(listOf(1, 2, 3).sumOf { it.toDouble() })
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let allCalls = memberCallExprIDs(named: "sumOf", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let calls = allCalls.filter { id in
            guard case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(id) else { return false }
            if case .nameRef = ast.arena.expr(receiver) { return false }
            return true
        }
        #expect(calls.count == 3, "Expected three user sumOf calls, got \(calls)")

        let expectedReturns: [TypeID] = [
            sema.types.intType,
            sema.types.uintType,
            sema.types.doubleType,
        ]
        for (callID, expectedReturn) in zip(calls, expectedReturns) {
            let binding = try #require(sema.bindings.callBinding(for: callID))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.returnType == expectedReturn)
        }
        var lexicalCalls = 0
        var contextualCalls = 0
        var invalidRanges: [SourceRange] = []
        for id in allCalls {
            guard case let .memberCall(receiver, _, _, _, range) = ast.arena.expr(id),
                  case let .nameRef(receiverName, _) = ast.arena.expr(receiver) else { continue }
            if ctx.interner.resolve(receiverName) == "badValues" {
                invalidRanges.append(range)
                #expect(ctx.errorDiagnostics.contains { error in
                    ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0480"].contains(error.code)
                        && error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                })
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            if ctx.interner.resolve(receiverName) == "contextualValues" {
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(sema.bindings.exprType(for: id) == sema.types.intType)
                contextualCalls += 1
                continue
            }
            let receiverText = ctx.interner.resolve(receiverName)
            #expect(["values", "mutableValues", "mutableCollectionValues"].contains(receiverText))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["sumOf"])
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let declaredReceiver = try #require(signature.receiverType)
            guard case let .classType(classType) = sema.types.kind(of: declaredReceiver) else {
                Issue.record("Expected a nominal extension receiver")
                continue
            }
            let owner = try #require(sema.symbols.symbol(classType.classSymbol))
            let expectedOwner: String = switch receiverText {
            case "mutableValues": "MutableSet"
            case "mutableCollectionValues": "MutableCollection"
            default: "Collection"
            }
            #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", expectedOwner])
            #expect(binding.parameterMapping == [0: 0, 1: 1])
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            lexicalCalls += 1
        }
        #expect(lexicalCalls == 3)
        #expect(contextualCalls == 2)
        #expect(invalidRanges.count == 6)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(SourceRange(start: range.start, end: range.start)) }
        })
    }

    @Test
    func scopeFunctionInsideExplicitSumOfLambdaParameterResolves() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2)
            println(values.sumOf { x -> run { x } })
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let errorCodes = ctx.diagnostics.diagnostics
            .filter { $0.severity == .error }
            .map(\.code)
        #expect(
            errorCodes.isEmpty,
            "Expected `run` inside the `sumOf` selector to resolve, got diagnostics \(errorCodes)"
        )

        guard errorCodes.isEmpty else { return }
        let sumOfCalls = memberCallExprIDs(named: "sumOf", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let sumOfCall = try #require(sumOfCalls.first)
        let binding = try #require(sema.bindings.callBinding(for: sumOfCall))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.returnType == sema.types.intType)
    }
}

@Suite
struct ListToIntArrayResolutionTests {
    // Exercise both source and imported KLIB paths; the regression affected the latter.
    @Test(arguments: [false, true])
    func listConversionsKeepIntArrayResultType(useArtifact: Bool) throws {
        if useArtifact {
            TestStdlibCache.shared.prepare()
        }
        let ctx = makeContextFromSource("""
        fun check(values: List<Int>, collection: Collection<Int>) {
            val fromList: IntArray = values.toIntArray()
            val fromListLiteral: IntArray = listOf(1).toIntArray()
            val content: String = listOf(1, 2, 3).toIntArray().contentToString()
            val roundTrip: List<Int> = listOf(1, 2, 3).toIntArray().toList()
            val fromCollection: IntArray = collection.toIntArray()
            val fromArray: IntArray = arrayOf(1).toIntArray()
        }
        """, emit: useArtifact ? .executable : .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)
        if useArtifact {
            #expect(ctx.options.stdlibLibraryPath != nil)
        }
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected List<Int>.toIntArray() to resolve as IntArray, got: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let intArraySymbol = try #require(sema.symbols.lookup(fqName: KnownCompilerNames(interner: ctx.interner).kotlinIntArrayFQName))
        let intArrayType = sema.types.make(.classType(ClassType(
            classSymbol: intArraySymbol,
            args: [],
            nullability: .nonNull
        )))
        let toIntArray = ctx.interner.intern("toIntArray")
        var conversionTypes: [TypeID] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, callee, _, _, _) = ast.arena.expr(id),
                  callee == toIntArray,
                  let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let type = sema.bindings.exprType(for: id)
            else {
                continue
            }
            conversionTypes.append(type)
        }

        #expect(conversionTypes.count == 6)
        #expect(conversionTypes.allSatisfy { $0 == intArrayType }, "Expected all toIntArray calls to return IntArray")
    }
}
