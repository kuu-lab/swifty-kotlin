#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct MapHOFLoweringRoutingTests {
    @Test(arguments: [
        ("map", true), ("maxOfWithOrNull", true), ("trimEnd", true), ("collectLatest", true),
        ("onFailure", true), ("copyOf", true), ("sortedWith", true), ("map\u{212A}eys", true),
        ("sorted", false),
        ("MAP", false), ("mapSuffix", false), ("", false), ("ｍａｐ", false),
    ])
    func legacyCollectionHOFMembership(name: String, expected: Bool) {
        let interner = StringInterner()
        let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
        #expect(driver.callLowerer.isCollectionHOFCallee(interner.intern(name), interner: interner) == expected)
    }

    static let legacyMapHOFRuntimeOperations: Set<String> = [
        "map_map", "map_filter", "map_forEach",
        "map_mapValues", "map_mapKeys",
        "map_filterKeys", "map_filterValues",
        "map_flatMap", "map_any", "map_all", "map_none",
        "map_maxByOrNull", "map_minByOrNull",
    ]

    static let expectedSourceCallees: Set<String> = [
        "map", "filter", "filterNot", "mapNotNull", "forEach",
        "mapValues", "mapValuesTo", "mapKeys", "mapKeysTo",
        "filterKeys", "filterValues", "flatMap",
        "any", "all", "none",
    ]

    static let mapHOFSource = """
    fun main() {
        val m: Map<String, Int> = mapOf("a" to 1, "b" to 2, "c" to 3)
        println(m.map { it.value })
        println(m.filter { it.value > 1 })
        println(m.filterNot { it.value > 1 })
        println(m.mapNotNull { if (it.value > 1) it.value else null })
        m.forEach { println(it.key) }
        println(m.mapValues { it.value * 2 })
        val destValues = mutableMapOf<String, Int>()
        m.mapValuesTo(destValues) { it.value * 3 }
        println(destValues)
        println(m.mapKeys { it.key + "!" })
        val destKeys = mutableMapOf<String, Int>()
        m.mapKeysTo(destKeys) { it.key + "?" }
        println(destKeys)
        println(m.filterKeys { it != "a" })
        println(m.filterValues { it != 1 })
        println(m.flatMap { listOf(it.value, it.value) })
        println(m.any { it.value > 2 })
        println(m.all { it.value > 0 })
        println(m.none { it.value < 0 })
    }
    """

    static func allCallees(in module: KIRModule, interner: StringInterner) -> [String] {
        findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> String? in
                switch instruction {
                case let .call(_, callee, _, _, _, _, _, _):
                    return interner.resolve(callee)
                case let .virtualCall(_, callee, _, _, _, _, _, _):
                    return interner.resolve(callee)
                default:
                    return nil
                }
            }
        }
    }

    static func mapHOFCalls(
        in body: [KIRInstruction],
        interner: StringInterner
    ) -> [(name: String, symbol: SymbolID?)] {
        body.compactMap { instruction in
            guard case let .call(symbol, callee, _, _, _, _, _, _) = instruction else { return nil }
            let name = interner.resolve(callee)
            guard Self.expectedSourceCallees.contains(name) else { return nil }
            return (name, symbol)
        }
    }

    @Test
    func mapForEachResolvesMatchingCallbackArity() throws {
        let source = """
        fun visit(key: String, value: Int) { println(key + value) }
        fun main() {
            val m = mapOf("a" to 1, "b" to 2)
            m.forEach { key, value -> println(key.length + value) }
            m.forEach { (key, value) -> println(key.length + value) }
            m.forEach { entry -> println(entry.value) }
            m.forEach { println(it.key) }
            val action: (String, Int) -> Unit = { key, value -> println(key + value) }
            m.forEach(action)
            m.forEach(::visit)
        }
        """
        let ctx = try kirContext(from: source, moduleName: "MapForEachArity", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")

        let module = try runCollectionLiteralPassOnly(ctx)
        let sema = try #require(ctx.sema)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let calls = Self.mapHOFCalls(in: body, interner: ctx.interner).filter { $0.name == "forEach" }
        #expect(calls.count == 6)
        var arities: [Int] = []
        for call in calls {
            let symbol = try #require(call.symbol)
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            let callback = try #require(signature.parameterTypes.first)
            guard case let .functionType(functionType) = sema.types.kind(of: callback) else {
                Issue.record("forEach must take a function-typed callback")
                continue
            }
            arities.append(functionType.params.count)
        }
        #expect(arities == [2, 1, 1, 1, 2, 2])
        #expect(LoweringTestRuntime.operations(in: Self.allCallees(in: module, interner: ctx.interner))
            .intersection(Self.legacyMapHOFRuntimeOperations).isEmpty)
    }

    @Test(arguments: [
        "{ key, value, extra -> println(key) }",
        "{ key: Int, value: String -> println(key) }",
    ])
    func mapForEachRejectsIncompatibleCallbacks(callback: String) throws {
        let source = """
        fun main() {
            val m = mapOf("a" to 1)
            m.forEach \(callback)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], moduleName: "MapForEachInvalid", emit: .kirDump, includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "incompatible callback must not reach codegen")
    }

    @Test
    func sourceBackedMapHOFCallsSurviveCollectionLiteralLowering() throws {
        let ctx = try kirContext(from: Self.mapHOFSource, moduleName: "MapHOFRouting", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let initialModule = try #require(ctx.kir)
        let initialBody = try findKIRFunctionBody(named: "main", in: initialModule, interner: ctx.interner)
        let sourceCalls = Self.mapHOFCalls(in: initialBody, interner: ctx.interner)
        #expect(sourceCalls.count == Self.expectedSourceCallees.count, "expected \(Self.expectedSourceCallees.count) Map HOF calls; got \(sourceCalls.count)")

        for call in sourceCalls {
            let symbolID = try #require(call.symbol, "\(call.name): production KIR must carry a resolved symbol")
            let symbol = try #require(sema.symbols.symbol(symbolID), "\(call.name): symbol must be in the table")

            #expect(!symbol.flags.contains(.synthetic), "\(call.name) must not resolve to a synthetic stub")
            #expect(
                sema.symbols.externalLinkName(for: symbolID) == nil,
                "\(call.name) must not carry an external link name"
            )
            #expect(sema.symbols.isSourceBackedSymbol(symbolID), "\(call.name) must be source-backed")

            let fileID = try #require(sema.symbols.sourceFileID(for: symbolID), "\(call.name): missing source file")
            let sourcePath = ctx.sourceManager.path(of: fileID)
            #expect(
                sourcePath.hasPrefix("__bundled_kotlin/"),
                "\(call.name) must resolve into the bundled Kotlin stdlib; got \(sourcePath)"
            )
        }

        let module = try runCollectionLiteralPassOnly(ctx)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let survivors = Set(Self.mapHOFCalls(in: body, interner: ctx.interner).map(\.name))
        let missing = Self.expectedSourceCallees.subtracting(survivors).sorted()
        #expect(
            survivors == Self.expectedSourceCallees,
            "every Map HOF call must stay a source call; missing: \(missing)"
        )

        let callees = Set(Self.allCallees(in: module, interner: ctx.interner))
        let redirects = LoweringTestRuntime.operations(in: callees).intersection(Self.legacyMapHOFRuntimeOperations)
        #expect(
            redirects.isEmpty,
            "no legacy kk_map_* HOF rewrite may reach lowered KIR; got \(redirects.sorted())"
        )
    }

    @Test
    func userDefinedMapHOFNamedFunctionsAreNotRewritten() throws {
        let source = """
        fun Map<String, Int>.filterKeys(marker: Int): Int = marker + size

        fun Map<String, Int>.mapValues(marker: String): String = marker + size

        fun main() {
            val m = mapOf("a" to 1, "b" to 2)
            println(m.filterKeys(1))
            println(m.mapValues("m"))
        }
        """
        let ctx = try kirContext(from: source, moduleName: "MapHOFShadowing", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")

        let module = try runCollectionLiteralPassOnly(ctx)
        let mainBody = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let mainCallees = extractCallees(from: mainBody, interner: ctx.interner)
        #expect(mainCallees.contains("filterKeys"), "the user filterKeys must stay; callees: \(mainCallees)")
        #expect(mainCallees.contains("mapValues"), "the user mapValues must stay; callees: \(mainCallees)")

        let callees = Set(Self.allCallees(in: module, interner: ctx.interner))
        #expect(
            LoweringTestRuntime.operations(in: callees).intersection(Self.legacyMapHOFRuntimeOperations).isEmpty,
            "a user function may never be rewritten to a runtime bridge; callees: \(callees.sorted())"
        )
    }

    @Test
    func mapHOFCallsStayDirectCallsThroughVirtualDispatchedReceivers() throws {
        let source = """
        interface HasMap {
            val data: Map<String, Int>
        }
        class Impl(override val data: Map<String, Int>) : HasMap

        abstract class AbstractHolder {
            abstract val data: Map<String, Int>
            fun useIt(): Int {
                return data.mapValues { it.value + 1 }.filterKeys { it.isNotEmpty() }.size
            }
        }
        class ConcreteHolder(override val data: Map<String, Int>) : AbstractHolder()

        fun useInterface(h: HasMap): Int {
            return h.data.mapValues { it.value + 1 }.filterKeys { it.isNotEmpty() }.size
        }

        fun main() {
            val m: Map<String, Int> = mapOf("a" to 1, "b" to 2)
            val impl: HasMap = Impl(m)
            println(useInterface(impl))
            val holder: AbstractHolder = ConcreteHolder(m)
            println(holder.useIt())
        }
        """
        let ctx = try kirContext(from: source, moduleName: "MapHOFVirtualDispatch", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")

        let module = try runCollectionLiteralPassOnly(ctx)
        let virtualCallees = Set(findAllKIRFunctions(in: module).flatMap {
            extractVirtualCallees(from: $0.body, interner: ctx.interner)
        })
        #expect(
            !virtualCallees.isEmpty,
            "the source must actually exercise virtual dispatch (interface property / abstract method); got none"
        )
        #expect(
            virtualCallees.isDisjoint(with: ["mapValues", "filterKeys"]),
            "Map HOF names must never be dispatched as a virtualCall; got \(virtualCallees.sorted())"
        )

        let allCallees = Set(Self.allCallees(in: module, interner: ctx.interner))
        #expect(
            allCallees.isSuperset(of: ["mapValues", "filterKeys"]),
            "the Map HOF source calls must survive as direct calls; callees: \(allCallees.sorted())"
        )
        let redirects = LoweringTestRuntime.operations(in: allCallees).intersection(Self.legacyMapHOFRuntimeOperations)
        #expect(
            redirects.isEmpty,
            "no legacy kk_map_* HOF rewrite may reach lowered KIR; got \(redirects.sorted())"
        )
    }
}

@Suite
struct MapCountLoweringRoutingTests {
    private static let mapCountSource = """
    fun main() {
        val m = mapOf("a" to 1, "b" to 2, "c" to 3)
        println(m.count { it.value > 1 })

        val hm = hashMapOf("a" to 1, "b" to 2, "c" to 3)
        println(hm.count { it.value > 1 })

        val mm = mutableMapOf("a" to 1, "b" to 2)
        println(mm.count { it.value > 1 })

        val chained = mapOf("a" to 1, "b" to 2, "c" to 3).filterValues { it > 1 }
        println(chained.count { it.value > 1 })

        val asInterface: Map<String, Int> = mapOf("a" to 1, "b" to 2)
        println(asInterface.count { it.value > 1 })
    }
    """

    private static func countCalls(
        in body: [KIRInstruction],
        interner: StringInterner
    ) -> [(argumentCount: Int, symbol: SymbolID?)] {
        body.compactMap { instruction in
            guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction,
                  callee == KnownCompilerNames(interner: interner).count
            else { return nil }
            return (arguments.count, symbol)
        }
    }

    @Test
    func mapCountPredicateSurvivesAsSourceCallOnEveryMapReceiverShape() throws {
        let ctx = try kirContext(from: Self.mapCountSource, moduleName: "MapCountRouting", emit: .kirDump, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let initialModule = try #require(ctx.kir)
        let initialBody = try findKIRFunctionBody(named: "main", in: initialModule, interner: ctx.interner)
        let initialCalls = Self.countCalls(in: initialBody, interner: ctx.interner)
        #expect(initialCalls.count == 5, "expected 5 count(predicate) calls; got \(initialCalls.count)")
        for call in initialCalls {
            let symbolID = try #require(call.symbol, "every count(predicate) call must resolve to a symbol")
            #expect(sema.symbols.isSourceBackedSymbol(symbolID), "count(predicate) must be source-backed")
            #expect(!sema.symbols.isSyntheticStubSymbol(symbolID))
            let fileID = try #require(sema.symbols.sourceFileID(for: symbolID), "missing source file")
            #expect(ctx.sourceManager.origin(of: fileID)?.isBundledStdlib == true)
            let symbol = try #require(sema.symbols.symbol(symbolID))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "count"])
            let signature = try #require(sema.symbols.functionSignature(for: symbolID))
            let receiverType = try #require(signature.receiverType)
            let receiver = try #require(resolveClassTypeSymbol(receiverType, sema: sema))
            #expect(receiver.symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "Map"])
            #expect(signature.parameterTypes.count == 1)
            #expect(signature.returnType == sema.types.intType)
            let parameter = try #require(signature.parameterTypes.first)
            guard case let .functionType(predicate) = sema.types.kind(of: parameter) else {
                Issue.record("Map.count must take a predicate")
                continue
            }
            #expect(predicate.params.count == 1)
            #expect(predicate.returnType == sema.types.booleanType)
            let entryType = try #require(predicate.params.first)
            let entry = try #require(resolveClassTypeSymbol(entryType, sema: sema))
            #expect(entry.symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "Map", "Entry"])
        }

        let module = try runCollectionLiteralPassOnly(ctx)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)

        let countCalls = Self.countCalls(in: body, interner: ctx.interner)
        #expect(countCalls.count == 5, "expected 5 count(predicate) calls; got \(countCalls.count)")
        for call in countCalls {
            #expect(call.symbol != nil, "every Map.count(predicate) call must carry a resolved symbol")
        }

        let callees = Set(extractCallees(from: body, interner: ctx.interner))
        #expect(
            !LoweringTestRuntime.operations(in: callees).contains("map_count"),
            "The retired Map count bridge must never be emitted; callees: \(callees.sorted())"
        )

        let brokenCountRewrites = body.filter { instruction in
            guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction else { return false }
            return symbol == nil
                && callee == KnownCompilerNames(interner: ctx.interner).count
                && arguments.count == 3
        }
        #expect(
            brokenCountRewrites.isEmpty,
            "the legacy Map count(predicate) rewrite must stay deleted; found \(brokenCountRewrites.count)"
        )
    }
}

@Suite
struct StdlibDelegateKindDetectionTests {
    struct FactoryCases: Sendable {
        let name: String
        let bareName: StdlibDelegateKind
        let bareCall: StdlibDelegateKind
        let memberCall: StdlibDelegateKind
    }

    @Test(arguments: [
        FactoryCases(name: "lazy", bareName: .lazy, bareCall: .lazy, memberCall: .custom),
        FactoryCases(name: "observable", bareName: .custom, bareCall: .observable, memberCall: .observable),
        FactoryCases(name: "vetoable", bareName: .custom, bareCall: .vetoable, memberCall: .vetoable),
        FactoryCases(name: "notNull", bareName: .custom, bareCall: .notNull, memberCall: .notNull),
        FactoryCases(name: "other", bareName: .custom, bareCall: .custom, memberCall: .custom),
    ])
    func selectsFactoryByExpressionShape(_ cases: FactoryCases) {
        let arena = ASTArena()
        let interner = StringInterner()
        let range = makeRange()
        let name = interner.intern(cases.name)
        let receiver = arena.appendExpr(.nameRef(interner.intern("receiver"), range))
        let bareName = arena.appendExpr(.nameRef(name, range))
        let bareCall = arena.appendExpr(.call(callee: bareName, typeArgs: [], args: [], range: range))
        let memberCall = arena.appendExpr(.memberCall(
            receiver: receiver, callee: name, typeArgs: [], args: [], range: range
        ))
        let wrappedMemberCall = arena.appendExpr(.call(
            callee: memberCall, typeArgs: [], args: [], range: range
        ))
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)

        #expect(StdlibDelegateKind.detect(delegateExpr: bareName, ast: ast, interner: interner) == cases.bareName)
        #expect(StdlibDelegateKind.detect(delegateExpr: bareCall, ast: ast, interner: interner) == cases.bareCall)
        #expect(StdlibDelegateKind.detect(delegateExpr: memberCall, ast: ast, interner: interner) == cases.memberCall)
        #expect(StdlibDelegateKind.detect(delegateExpr: wrappedMemberCall, ast: ast, interner: interner) == cases.memberCall)
    }

    @Test func missingAndUnsupportedExpressionsAreCustom() {
        let arena = ASTArena()
        let interner = StringInterner()
        let range = makeRange()
        let lazyName = interner.intern("lazy")
        let bareName = arena.appendExpr(.nameRef(lazyName, range))
        let bareCall = arena.appendExpr(.call(callee: bareName, typeArgs: [], args: [], range: range))
        let callOfCall = arena.appendExpr(.call(callee: bareCall, typeArgs: [], args: [], range: range))
        let safeMemberCall = arena.appendExpr(.safeMemberCall(
            receiver: bareName, callee: interner.intern("observable"), typeArgs: [], args: [], range: range
        ))
        let invalid = ExprID(rawValue: .max)
        let invalidCall = arena.appendExpr(.call(callee: invalid, typeArgs: [], args: [], range: range))
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)

        for expression in [nil, invalid, invalidCall, callOfCall, safeMemberCall] {
            #expect(StdlibDelegateKind.detect(delegateExpr: expression, ast: ast, interner: interner) == .custom)
        }
    }
}

@Suite
struct ListGroupingRewriteKIRTests {
    private static let source = """
    fun main() {
        val values = listOf(1, 2, 3, 4, 5)
        val modulus = 2
        val offset = 100
        val groupedSingleNoCapture = values.groupBy { it % 2 }
        val groupedSingleCapture = values.groupBy { it % modulus }
        val groupedDualNoCapture = values.groupBy({ it % 2 }, { it * 10 })
        val groupedDualCapture = values.groupBy({ it % modulus }, { it + offset })
        val associatedSingleNoCapture = values.associateBy { it % 2 }
        val associatedSingleCapture = values.associateBy { it % modulus }
        val associatedDualNoCapture = values.associateBy({ it % 2 }, { it * 10 })
        val associatedDualCapture = values.associateBy({ it % modulus }, { it + offset })
        val empty = emptyList<Int>()
        val emptyGroupedSingle = empty.groupBy { it % 2 }
        val emptyGroupedDual = empty.groupBy({ it % modulus }, { it + offset })
        val emptyAssociatedSingle = empty.associateBy { it % 2 }
        val emptyAssociatedDual = empty.associateBy({ it % modulus }, { it + offset })
    }
    """

    private static let sourceCallees = [
        "groupBy", "groupBy", "groupBy", "groupBy",
        "associateBy", "associateBy", "associateBy", "associateBy",
        "groupBy", "groupBy", "associateBy", "associateBy",
    ]

    private static let argumentCounts = [
        2, 2, 3, 3,
        2, 2, 3, 3,
        2, 3, 2, 3,
    ]

    private static func calls(
        named names: Set<String>,
        in body: [KIRInstruction],
        interner: StringInterner
    ) -> [(name: String, symbol: SymbolID?, arguments: [KIRExprID], result: KIRExprID?, index: Int)] {
        body.enumerated().compactMap { index, instruction in
            guard case let .call(symbol, callee, arguments, result, _, _, _, _) = instruction else { return nil }
            let name = interner.resolve(callee)
            guard names.contains(name) else { return nil }
            return (name, symbol, arguments, result, index)
        }
    }

    @Test
    func preservesSingleAndDualSourceSelectorsWithAndWithoutCapture() throws {
        let ctx = try kirContext(from: Self.source, moduleName: "ListGroupingRewriteKIR", includeStdlib: true)
        let initialModule = try #require(ctx.kir)
        let initialBody = try findKIRFunctionBody(named: "main", in: initialModule, interner: ctx.interner)
        let sourceCalls = Self.calls(named: Set(Self.sourceCallees), in: initialBody, interner: ctx.interner)
        #expect(sourceCalls.map(\.name) == Self.sourceCallees)

        #expect(sourceCalls.map(\.arguments.count) == Self.argumentCounts)
        let sema = try #require(ctx.sema)
        for index in sourceCalls.indices {
            let call = sourceCalls[index]
            let symbol = try #require(call.symbol)
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            let dualSelector = call.arguments.count == 3
            let selectorPositions = dualSelector ? [1, 2] : [1]
            let captures = index % 2 == 1
            for position in selectorPositions {
                let callable = initialModule.arena.callableValueInfo(for: call.arguments[position])
                #expect((callable?.captureArguments.isEmpty ?? true) == !captures)
            }
        }

        let module = try runCollectionLiteralPassOnly(ctx)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let loweredCalls = Self.calls(named: Set(Self.sourceCallees), in: body, interner: ctx.interner)
        #expect(loweredCalls.map(\.name) == Self.sourceCallees)
        #expect(loweredCalls.map(\.arguments) == sourceCalls.map(\.arguments))
    }
}
#endif
