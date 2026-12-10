#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct SequenceTerminalPlannerTests {
    typealias Planner = LeanSequenceTerminalPlanner
    typealias Receiver = Planner.Input.ReceiverRepresentation

    private func input(
        _ calleeName: String,
        declarationFQName: String? = nil,
        hasResolvedSymbol: Bool = false,
        isFunctionSymbol: Bool = false,
        sourceBackedSymbol: Bool = false,
        receiver: Receiver = .runtimeBox,
        argumentCount: Int = 1
    ) -> Planner.Input {
        Planner.Input(
            calleeName: calleeName,
            declarationFQName: declarationFQName,
            hasResolvedSymbol: hasResolvedSymbol,
            isFunctionSymbol: isFunctionSymbol,
            sourceBackedSymbol: sourceBackedSymbol,
            hasReceiver: argumentCount > 0,
            receiver: receiver,
            argumentCount: argumentCount
        )
    }

    @Test(arguments: [
        ("first", Planner.Terminal.first),
        ("firstOrNull", Planner.Terminal.firstOrNull),
        ("last", Planner.Terminal.last),
        ("lastOrNull", Planner.Terminal.lastOrNull),
        ("single", Planner.Terminal.single),
        ("singleOrNull", Planner.Terminal.singleOrNull),
        ("count", Planner.Terminal.count),
    ])
    func runtimeBoxTerminalsSelectTheirRuntimeCallee(name: String, terminal: Planner.Terminal) throws {
        for owner in ["kotlin.sequences", "kotlin.collections"] {
            let decision = try #require(Planner.decision(input(
                name,
                declarationFQName: "\(owner).\(name)",
                hasResolvedSymbol: true,
                isFunctionSymbol: true
            )))
            #expect(decision.action == .rewriteRuntimeCall)
            #expect(decision.terminal == terminal)
            #expect(terminal.runtimeCallee.hasPrefix("kk_sequence_"))
        }
    }

    @Test
    func unresolvedPlainNamesMatchAndLinkedSymbolsUseTheirDeclarationName() throws {
        let unresolved = try #require(Planner.decision(input("singleOrNull")))
        #expect(unresolved.action == .rewriteRuntimeCall)
        #expect(unresolved.terminal == .singleOrNull)

        let linked = try #require(Planner.decision(input(
            "kk_fn_single_opaque_link_name",
            declarationFQName: "kotlin.sequences.single",
            hasResolvedSymbol: true,
            isFunctionSymbol: true
        )))
        #expect(linked.action == .rewriteRuntimeCall)
        #expect(linked.terminal == .single)
    }

    @Test(arguments: ["first", "firstOrNull", "last", "lastOrNull", "single", "singleOrNull", "count"])
    func predicateOverloadsKeepTheirSourceImplementation(name: String) throws {
        let decision = try #require(Planner.decision(input(name, argumentCount: 2)))
        #expect(decision.action == .keepSourceImplementation)
        #expect(decision.terminal != nil)
    }

    @Test
    func nonBoxSourceBackedCallsAndNonSequenceReceiversStayOnTheSourcePath() throws {
        for receiver in [Receiver.sourceObject, .unknown, .notSequence] {
            let decision = try #require(Planner.decision(input(
                "first",
                declarationFQName: "kotlin.sequences.first",
                hasResolvedSymbol: true,
                isFunctionSymbol: true,
                sourceBackedSymbol: true,
                receiver: receiver
            )))
            #expect(decision.action == .preserveSourceCall)
        }

        let sourceObject = try #require(Planner.decision(input(
            "single",
            declarationFQName: "kotlin.sequences.single",
            hasResolvedSymbol: true,
            isFunctionSymbol: true,
            receiver: .sourceObject
        )))
        #expect(sourceObject.action == .keepSourceImplementation)
    }

    @Test(arguments: [
        ("app.first", true),
        ("kotlin.sequences.first", false),
    ])
    func resolvedNonStdlibOrNonFunctionNamesDoNotUseTheBareCallee(
        declarationFQName: String,
        isFunctionSymbol: Bool
    ) throws {
        let decision = try #require(Planner.decision(input(
            "first",
            declarationFQName: declarationFQName,
            hasResolvedSymbol: true,
            isFunctionSymbol: isFunctionSymbol
        )))
        #expect(decision.action == .unmatched)
        #expect(decision.terminal == nil)
    }
}
#endif
