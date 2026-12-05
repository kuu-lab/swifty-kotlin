@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct ReceiverConstraintFeasibilityLeanTests {
    @Test func mergePreservesSignatureOrderAndAppendsOnlyNewSymbolBounds() {
        let first = TypeID(rawValue: 1)
        let second = TypeID(rawValue: 2)
        let third = TypeID(rawValue: 3)
        let fourth = TypeID(rawValue: 4)

        #expect(LeanParser.mergeReceiverBounds(signature: [], symbol: []) == [])
        #expect(LeanParser.mergeReceiverBounds(signature: [], symbol: [third]) == [third])
        #expect(LeanParser.mergeReceiverBounds(
            signature: [second, first, second],
            symbol: [first, third, second, fourth, third]
        ) == [second, first, second, third, fourth, third])
    }

    @Test func comparisonDependsOnSubstitutedBoundKindAndNominalHeads() {
        let actual = SymbolID(rawValue: 1)
        let other = SymbolID(rawValue: 2)
        #expect(LeanParser.receiverComparison(unresolvedBound: true, actualHead: actual, targetHead: nil) == .accept)
        #expect(LeanParser.receiverComparison(unresolvedBound: false, actualHead: actual, targetHead: actual) == .accept)
        #expect(LeanParser.receiverComparison(unresolvedBound: false, actualHead: actual, targetHead: other) == .nominal)
        #expect(LeanParser.receiverComparison(unresolvedBound: false, actualHead: actual, targetHead: nil) == .structural)
        #expect(LeanParser.receiverComparison(unresolvedBound: false, actualHead: nil, targetHead: actual) == .structural)
    }

    @Test(arguments: ["", "?"])
    func genericReceiversUseAllBoundsDuringLambdaContextualTyping(nullable: String) throws {
        let ctx = try semaContext(from: """
        interface Common
        interface SelfBound<T>
        interface Other
        class Good : Common, SelfBound<Good>
        class Alternate : Common, Other
        class TextInput(val text: String)
        class CountInput(val count: Int)

        fun <T> T\(nullable).selectWithBounds(block: (TextInput) -> String): String
            where T : Common, T : SelfBound<T> = block(TextInput("ok"))
        fun <T> T\(nullable).selectWithBounds(block: (CountInput) -> Int): Int
            where T : Common, T : Other = block(CountInput(1))

        fun useGood(receiver: Good\(nullable)) {
            val result = receiver.selectWithBounds { it.text }
        }
        fun useAlternate(receiver: Alternate\(nullable)) {
            val result = receiver.selectWithBounds { it.count }
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "selectWithBounds", in: ast, interner: ctx.interner)
        #expect(calls.count == 2)
        let returnTypes = try calls.map { call in
            let binding = try #require(sema.bindings.callBinding(for: call))
            return try #require(sema.symbols.functionSignature(for: binding.chosenCallee)).returnType
        }
        #expect(Set(returnTypes) == [sema.types.stringType, sema.types.intType])
    }

    @Test func structuralReceiversUseFunctionSubtypingDuringLambdaContextualTyping() throws {
        let ctx = try semaContext(from: """
        class TextInput(val text: String)
        class CountInput(val count: Int)

        fun (() -> String).selectWithFunction(block: (TextInput) -> String): String = block(TextInput(this()))
        fun (() -> Int).selectWithFunction(block: (CountInput) -> Int): Int = block(CountInput(this()))

        fun useString(receiver: () -> String) {
            val result = receiver.selectWithFunction { it.text }
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(memberCallExprIDs(named: "selectWithFunction", in: ast, interner: ctx.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.returnType == sema.types.stringType)
    }
}
