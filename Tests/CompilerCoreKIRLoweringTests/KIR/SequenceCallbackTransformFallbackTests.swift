@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceCallbackFallbackTests {
    @Test(arguments: ["indexOfFirst", "indexOfLast"])
    func unresolvedMemberPreservesCapturingCallbackAndThrowingABI(_ member: String) throws {
        let lambda = "value >= cutoff"
        let context = makeContextFromSource("""
        fun probe(values: Sequence<Int>, cutoff: Int) = values.\(member) { value -> \(lambda) }
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        let calls = body.filter {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return context.interner.resolve(callee) == "kk_sequence_" + member
        }
        #expect(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, thrown, _, _) = try #require(calls.first) else {
            Issue.record("Expected one fallback call")
            return
        }
        #expect(symbol == nil)
        #expect(canThrow)
        #expect(thrown == nil)
        try #require(arguments.count == 3)
        guard case .symbolRef? = module.arena.expr(arguments[1]) else {
            Issue.record("Expected the callback function address between receiver and capture")
            return
        }
        #expect(module.arena.expr(arguments[2]) != .intLiteral(0))
    }

    @Test(arguments: ["firstNotNullOf", "firstNotNullOfOrNull"])
    func firstNotNullRequiresOrdinaryDeclaration(_ member: String) throws {
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, cutoff: Int) =
                values.\(member) { value -> if (value >= cutoff) value else null }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: member)],
            includeStdlib: false
        )
        let context = makeContextFromSource("""
        fun Sequence<Int>.\(member)(transform: (Int) -> Int?): Int = transform(7) ?: 19
        fun probe(values: Sequence<Int>, cutoff: Int) =
            values.\(member)(transform = { value -> if (value >= cutoff) value else null })
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let source = try findKIRFunction(named: member, in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == source.symbol
        })
    }

    @Test
    func authoritativeKotlinExtensionIsNotReplacedByRuntimeSelector() throws {
        let context = makeContextFromSource("""
        fun Sequence<Int>.indexOfFirst(predicate: (Int) -> Boolean): Int = if (predicate(7)) 72 else 19
        fun probe(values: Sequence<Int>, cutoff: Int) = values.indexOfFirst { value -> value >= cutoff }
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let source = try findKIRFunction(named: "indexOfFirst", in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == source.symbol
        })
        #expect(!extractCallees(from: probe, interner: context.interner).contains("kk_sequence_indexOfFirst"))
    }
    @Test(arguments: ["onEach", "onEachIndexed"])
    func sideEffectTransformsRequireAndPreserveOrdinaryDeclarations(_ member: String) throws {
        let (callbackType, invokeAction, lambda) = switch member {
        case "onEach":
            ("(Int) -> Unit", "action(7)", "value -> observe(value + cutoff)")
        default:
            ("(Int, Int) -> Unit", "action(0, 7)", "index, value -> observe(index + value + cutoff)")
        }
        _ = try semaContext(
            from: """
            fun observe(value: Int): Unit {}
            fun probe(xs: Sequence<Int>, cutoff: Int) = xs.\(member) { \(lambda) }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: member)],
            includeStdlib: false
        )
        let context = makeContextFromSource("""
        fun observe(value: Int): Unit {}
        fun Sequence<Int>.\(member)(action: \(callbackType)): Int { \(invokeAction); return 72 }
        fun probe(xs: Sequence<Int>, cutoff: Int): Int = xs.\(member)(action = { \(lambda) })
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let source = try findKIRFunction(named: member, in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == source.symbol
        })
    }

}

@Suite
struct SequenceTransformFallbackTests {
    @Test(arguments: [
        "filter", "flatMap", "flatMapIndexed", "sortedBy", "sortedByDescending",
    ])
    func capturingCallKeepsFunctionEnvironmentAndEffect(_ member: String) throws {
        let lambda = switch member {
        case "filter": "value -> value >= cutoff"
        case "flatMap": "value -> if (value >= cutoff) values else values"
        case "flatMapIndexed": "index, value -> if (index + value >= cutoff) values else values"
        default: "value -> value + cutoff"
        }
        let canThrowExpected = !["filter", "flatMap", "flatMapIndexed"].contains(member)
        let context = makeContextFromSource("""
        fun probe(values: Sequence<Int>, cutoff: Int) = values.\(member) { \(lambda) }
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        let calls = body.filter {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return context.interner.resolve(callee) == "kk_sequence_" + member
        }
        #expect(calls.count == 1)
        guard case let .call(symbol, _, arguments, _, canThrow, thrown, _, _) = try #require(calls.first) else {
            Issue.record("Expected one transformation fallback")
            return
        }
        #expect(symbol == nil)
        #expect(canThrow == canThrowExpected)
        #expect(thrown == nil)
        try #require(arguments.count == 3)
        guard case .symbolRef? = module.arena.expr(arguments[1]) else {
            Issue.record("Expected the callback address followed by its environment")
            return
        }
        #expect(module.arena.expr(arguments[2]) != .intLiteral(0))
    }

    @Test
    func selectedKotlinTransformDoesNotUseTheRuntimeFallback() throws {
        let context = makeContextFromSource("""
        fun Sequence<Int>.filter(userPredicate: (Int) -> Boolean): Int = if (userPredicate(8)) 1 else 0
        fun probe(values: Sequence<Int>, cutoff: Int) = values.filter(userPredicate = { value -> value >= cutoff })
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let function = try findKIRFunction(named: "filter", in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == function.symbol
        })
        #expect(!extractCallees(from: probe, interner: context.interner).contains("kk_sequence_filter"))
    }

    @Test(arguments: ["map", "mapNotNull", "mapIndexed", "mapIndexedNotNull", "filterIndexed"])
    func migratedTransformsRequireAndPreserveOrdinaryDeclarations(_ member: String) throws {
        let (callbackType, body, lambda) = switch member {
        case "map":
            ("(Int) -> Int", "userTransform(7)", "value -> value + cutoff")
        case "mapNotNull":
            ("(Int) -> Int?", "userTransform(7) ?: 9", "value -> if (value >= cutoff) value else null")
        case "mapIndexed":
            ("(Int, Int) -> Int", "userTransform(0, 7)", "index, value -> index + value + cutoff")
        case "mapIndexedNotNull":
            ("(Int, Int) -> Int?", "userTransform(0, 7) ?: 9", "index, value -> if (value >= cutoff) value + index else null")
        default:
            ("(Int, Int) -> Boolean", "if (userTransform(0, 7)) 1 else 0", "index, value -> index + value >= cutoff")
        }
        _ = try semaContext(
            from: """
            fun probe(values: Sequence<Int>, cutoff: Int) = values.\(member) { \(lambda) }
            """,
            expecting: [.error("KSWIFTK-SEMA-0024", containing: member)],
            includeStdlib: false
        )
        let context = makeContextFromSource("""
        fun Sequence<Int>.\(member)(userTransform: \(callbackType)): Int = \(body)
        fun probe(values: Sequence<Int>, cutoff: Int): Int =
            values.\(member)(userTransform = { \(lambda) })
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let source = try findKIRFunction(named: member, in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == source.symbol
        })
    }
}
