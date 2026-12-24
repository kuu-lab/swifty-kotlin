import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceTerminalFallbackTests {
    @Test(arguments: ["requireNoNulls", "firstOrNull", "count", "unzip"])
    func receiverOnlyFallbackKeepsTheRawThrowingEffect(_ member: String) throws {
        let element = switch member {
        case "requireNoNulls": "Int?"
        case "unzip": "Pair<Int, Int>"
        default: "Int"
        }
        let canThrowExpected = member == "firstOrNull" || member == "count"
        let context = makeContextFromSource("""
        fun probe(values: Sequence<\(element)>) = values.\(member)()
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
            Issue.record("Expected one terminal fallback")
            return
        }
        #expect(symbol == nil)
        #expect(arguments.count == 1)
        #expect(canThrow == canThrowExpected)
        #expect(thrown == nil)
    }

    @Test(arguments: ["firstOrNull", "unzip"])
    func selectedSourceTerminalDoesNotUseTheCompatibilityBridge(_ member: String) throws {
        let context = makeContextFromSource("""
        fun Sequence<Int>.\(member)(): Int = 72
        fun probe(values: Sequence<Int>) = values.\(member)()
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let function = try findKIRFunction(named: member, in: module, interner: context.interner)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(body.contains {
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = $0 else { return false }
            return symbol == function.symbol && arguments.count == 1
        })
        #expect(!extractCallees(from: body, interner: context.interner).contains("kk_sequence_" + member))
    }
}
