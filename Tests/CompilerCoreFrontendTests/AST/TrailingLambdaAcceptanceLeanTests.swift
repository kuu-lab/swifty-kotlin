@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct TrailingLambdaAcceptanceLeanTests {
    private func word(_ bits: [Int]) -> UInt64 {
        bits.reduce(UInt64(0)) { $0 | (UInt64(1) << UInt64($1)) }
    }

    private func decision(_ words: [UInt64]) -> Bool? {
        LeanParser.trailingLambdaAcceptance([UInt64(words.count)] + words)
    }

    @Test
    func bridgeAcceptanceDecisions() throws {
        let identifier = word([8])
        #expect(try #require(decision([])) == false)
        #expect(try #require(decision([identifier, word([0]), word([1])])) == true)
        #expect(try #require(decision([word([0]), identifier, word([1])])) == false)
        #expect(try #require(decision([identifier, word([6]), identifier, word([7])])) == true)
        #expect(try #require(decision([word([12]), identifier])) == true)
        #expect(try #require(decision([word([9]), identifier])) == false)
        #expect(try #require(decision([identifier, word([15])])) == true)
    }

    @Test(arguments: [
        "foo()",
        "foo(bar(1))",
        "(1)",
        "foo<T>",
        "foo<Map<K, V>>",
        "<T>",
        "fun f(): Int",
        "object : I",
        "class C",
        "interface I",
        "val value",
        "val value = Unit",
        "val o = object : I",
        "var o: I = object : Outer.I",
        "val o = object : I {}",
        "val result = object : I {}.value",
        "x = try",
        "x = when",
        "label@ do",
        "x = suspend",
        "x = init",
        "foo() + bar",
        "foo()[0]",
        "run { 1 }",
    ])
    func matchesLegacySwift(source: String) {
        let tokens = Array(lex(source).tokens.dropLast())
        let input = Comment(rawValue: source.debugDescription)
        #expect(
            BuildASTPhase.canAcceptTrailingLambda(on: tokens)
                == BuildASTPhase.legacyCanAcceptTrailingLambda(on: tokens),
            input
        )
    }

    @Test
    func trailingLambdaStillParsesAsPartOfCall() throws {
        let (_, ctx) = try buildASTModule(from: """
        fun run(block: () -> Unit) = block()
        fun test() {
            run { }
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
    }
}
