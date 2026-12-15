@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct LambdaCaptureEligibilityTests {
    enum Binding: CaseIterable {
        case local
        case delegate
        case outerReceiver
        case implicitReceiver
    }

    @Test(arguments: Binding.allCases, [-10, -21, -20, -22, -23, 12] as [Int32])
    func resolvesOwnSymbolsAndBoundCapturesWithoutLookups(binding: Binding, candidate: Int32) {
        let captured = LeanLambdaCaptureEligibility.canCapture(
            candidate: SymbolID(rawValue: candidate),
            ownReceiver: SymbolID(rawValue: -10),
            ownParameters: -22 ... -20,
            hasLocalValue: binding == .local,
            hasDelegateStorage: binding == .delegate,
            hasOuterReceiver: binding == .outerReceiver,
            hasActiveReceiver: binding == .implicitReceiver,
            sameOwnerReceiver: {
                Issue.record("Unexpected receiver owner lookup")
                return false
            },
            enclosingInnerInstance: {
                Issue.record("Unexpected enclosing instance lookup")
                return false
            },
            semanticKind: {
                Issue.record("Unexpected semantic lookup")
                return .missing
            },
            reifiedToken: {
                Issue.record("Unexpected reified token lookup")
                return false
            },
            contractInitialization: {
                Issue.record("Unexpected contract lookup")
                return false
            }
        )

        #expect(captured == (candidate == -23 || candidate == 12))
    }

    @Test
    func onlyRunsLookupsRequestedByLean() {
        let scenarios: [(
            sameOwner: Bool,
            enclosingInstance: Bool,
            semanticKind: LeanLambdaCaptureEligibility.SemanticKind,
            token: Bool,
            contract: Bool,
            capture: Bool,
            lookups: [String]
        )] = [
            (true, true, .reifiedTypeParameter, false, true, true, ["receiver"]),
            (false, true, .missing, false, true, true, ["receiver", "inner"]),
            (false, false, .missing, true, true, false, ["receiver", "inner", "semantic"]),
            (false, false, .reifiedTypeParameter, false, true, false, ["receiver", "inner", "semantic", "token"]),
            (false, false, .reifiedTypeParameter, true, false, true, ["receiver", "inner", "semantic", "token"]),
            (false, false, .ordinary, true, false, false, ["receiver", "inner", "semantic", "contract"]),
            (false, false, .ordinary, false, true, true, ["receiver", "inner", "semantic", "contract"]),
        ]

        for scenario in scenarios {
            var lookups: [String] = []
            let captured = LeanLambdaCaptureEligibility.canCapture(
                candidate: SymbolID(rawValue: -1),
                ownReceiver: SymbolID(rawValue: -10),
                ownParameters: nil,
                hasLocalValue: false,
                hasDelegateStorage: false,
                hasOuterReceiver: false,
                hasActiveReceiver: false,
                sameOwnerReceiver: {
                    lookups.append("receiver")
                    return scenario.sameOwner
                },
                enclosingInnerInstance: {
                    lookups.append("inner")
                    return scenario.enclosingInstance
                },
                semanticKind: {
                    lookups.append("semantic")
                    return scenario.semanticKind
                },
                reifiedToken: {
                    lookups.append("token")
                    return scenario.token
                },
                contractInitialization: {
                    lookups.append("contract")
                    return scenario.contract
                }
            )

            #expect(captured == scenario.capture)
            #expect(lookups == scenario.lookups)
        }
    }

    @Test
    func receiverLambdaCapturesOnlyTheEnclosingParameter() throws {
        let context = try kirContext(from: """
            fun make(base: Int): Int.(Int) -> Int =
                { increment -> base + this + increment }
            """, includeStdlib: false)
        let module = try #require(context.kir)
        let make = try findKIRFunction(named: "make", in: module, interner: context.interner)
        let lambda = try #require(try findKIRLambdaFunctions(in: context).first)
        let captureArguments = try #require(module.arena.lambdaCaptureArgsBySymbol[lambda.symbol])
        let base = try #require(make.params.first)

        #expect(captureArguments.map { module.arena.expr($0) } == [.symbolRef(base.symbol)])
        #expect(lambda.params.count == 3)
    }
}
