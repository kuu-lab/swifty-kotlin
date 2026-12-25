import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceTransformFallbackTests {
    @Test(arguments: [
        "map", "filter", "flatMap", "flatMapIndexed", "sortedBy", "sortedByDescending",
        "mapNotNull", "mapIndexedNotNull", "mapIndexed", "filterIndexed",
    ])
    func capturingCallKeepsFunctionEnvironmentAndEffect(_ member: String) throws {
        let lambda = switch member {
        case "filter": "value -> value >= cutoff"
        case "flatMap": "value -> if (value >= cutoff) values else values"
        case "flatMapIndexed": "index, value -> if (index + value >= cutoff) values else values"
        case "mapNotNull": "value -> if (value >= cutoff) value else null"
        case "mapIndexedNotNull": "index, value -> if (value >= cutoff) value + index else null"
        case "mapIndexed": "index, value -> index + value + cutoff"
        case "filterIndexed": "index, value -> index + value >= cutoff"
        default: "value -> value + cutoff"
        }
        let canThrowExpected = !["map", "filter", "flatMap", "flatMapIndexed"].contains(member)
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
}
