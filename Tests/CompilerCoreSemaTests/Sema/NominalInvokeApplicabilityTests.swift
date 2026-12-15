@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NominalInvokeApplicabilityTests {
    @Test
    func selectsFirstApplicableTierOrFallsBackToFirstNonemptyTier() {
        let tiers = LeanParser.NominalInvokeTier.allCases
        let statuses = LeanParser.NominalInvokeTierStatus.allCases
        for member in statuses {
            for dispatch in statuses {
                for scoped in statuses {
                    let responses = [member, dispatch, scoped]
                    var queried: [LeanParser.NominalInvokeTier] = []
                    let selected = LeanParser.selectNominalInvokeTier { tier in
                        queried.append(tier)
                        return responses[Int(tier.rawValue)]
                    }
                    let applicable = responses.firstIndex(of: .applicable)
                    let expected = (applicable ?? responses.firstIndex { $0 != .empty }).map { tiers[$0] }
                    #expect(selected == expected, "Tier statuses: \(responses)")
                    #expect(queried == Array(tiers.prefix(applicable.map { $0 + 1 } ?? tiers.count)))
                }
            }
        }
    }

    @Test
    func matchesImplicitExplicitAndUnknownLambdaArities() {
        let arities: [Int?] = [nil] + (0...4).map(Optional.some)
        for arity in 0...4 {
            for expectedArity in arities {
                for acceptsUnknown in [false, true] {
                    let expected = expectedArity.map { arity == 0 ? $0 <= 1 : arity == $0 } ?? acceptsUnknown
                    #expect(LeanParser.nominalInvokeLambdaMatchesArity(
                        arity, expectedArity: expectedArity, acceptsUnknownArity: acceptsUnknown
                    ) == expected)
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
