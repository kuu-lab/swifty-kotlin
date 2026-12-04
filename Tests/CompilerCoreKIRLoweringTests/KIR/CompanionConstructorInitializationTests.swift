@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CompanionConstructorInitializationTests {
    @Test(arguments: [false, true], [false, true])
    func guardPreservesConstructorArgumentEvaluationOrder(
        qualified: Bool,
        hasInlineArgument: Bool
    ) throws {
        let subject = """
        class Subject(first: Int, second: Int, last: Int) {
            companion object { init { record(4) } }
            init { record(5) }
        }
        """
        let target = qualified ? "Outer.Subject" : "Subject"
        let second = hasInlineArgument ? "inlineSecond" : "regularSecond"
        let context = try kirContext(from: """
        var state = 0
        fun record(value: Int): Int { state = state * 10 + value; return value }
        fun first(): Int = record(1)
        inline fun inlineSecond(block: () -> Int): Int = block()
        fun regularSecond(block: () -> Int): Int = block()
        fun last(): Int = record(3)
        \(qualified ? "class Outer { \(subject) }" : subject)
        fun main() { \(target)(first(), \(second) { record(2) }, last()) }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: context.interner)
        let calls = extractCallees(from: body, interner: context.interner)
        let guardCall = try #require(calls.first { $0.hasPrefix("__companion_lazy_init_") })
        let relevantCalls = calls.filter { [guardCall, "first", second, "last"].contains($0) }
        let arguments = ["first", second, "last"]
        #expect(relevantCalls == (hasInlineArgument ? arguments + [guardCall] : [guardCall] + arguments))
    }

    @Test
    func blockOnlyConstructorUsesBlockGuard() throws {
        let context = try kirContext(from: """
        var state = 0
        fun argument(): Int { state = 1; return state }
        class BlockOnly(value: Int) {
            companion { val initialized = argument() }
        }
        class Plain(value: Int)
        fun blockOnly() { BlockOnly(argument()) }
        fun plain() { Plain(argument()) }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let blockCalls = try extractCallees(
            from: findKIRFunctionBody(named: "blockOnly", in: module, interner: context.interner),
            interner: context.interner
        )
        let guardCall = try #require(blockCalls.first { $0.hasPrefix("__object_lazy_init_") })
        #expect(blockCalls.filter { $0 == guardCall || $0 == "argument" } == [guardCall, "argument"])

        let plainCalls = try extractCallees(
            from: findKIRFunctionBody(named: "plain", in: module, interner: context.interner),
            interner: context.interner
        )
        #expect(!plainCalls.contains { $0.hasPrefix("__object_lazy_init_") || $0.hasPrefix("__companion_lazy_init_") })
    }
}
