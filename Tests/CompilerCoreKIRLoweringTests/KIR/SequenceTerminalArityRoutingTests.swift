import Testing
import RuntimeABI
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceTerminalArityRoutingTests {
    @Test
    func shuffledAndAnyRetainOnlyTheirExistingValidUnboundRoutes() throws {
        let fixture = makeSemaModule()
        fixture.types.symbolTable = fixture.symbols
        let interner = fixture.interner
        let sequenceSymbol = fixture.symbols.define(
            kind: .interface, name: interner.intern("Sequence"),
            fqName: ["kotlin", "sequences", "Sequence"].map(interner.intern),
            declSite: nil, visibility: .public, flags: []
        )
        let receiverType = fixture.types.make(.classType(ClassType(
            classSymbol: sequenceSymbol, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let lowerer = CallLowerer(driver: KIRLoweringDriver(ctx: KIRLoweringContext()))
        let receiver = ExprID(rawValue: 0)
        func route(_ member: String, _ arity: Int) -> InternedString? {
            lowerer.unresolvedSyntheticMemberCallee(
                memberName: interner.intern(member), receiverExpr: receiver,
                receiverType: receiverType, argumentCount: arity,
                sema: fixture.ctx, interner: interner
            )
        }
        let shuffled = try #require(route("shuffled", 0))
        let randomized = try #require(route("shuffled", 1))
        #expect(shuffled != randomized)
        for (link, arity) in [(shuffled, 1), (randomized, 2)] {
            let abi = try #require(RuntimeABISpec.byName[interner.resolve(link)])
            #expect(abi.parameters.count - (abi.parameters.last?.isThrownResult == true ? 1 : 0) == arity)
        }
        let any = try #require(route("any", 0))
        #expect(RuntimeABISpec.byName[interner.resolve(any)] != nil)
        for member in ["shuffled", "any"] {
            for arity in [-1, 2, 3] {
                #expect(route(member, arity) == nil, "\(member)/\(arity)")
            }
        }
    }

    @Test(arguments: ["unzip", "toMutableList"])
    func receiverOnlyTerminalDoesNotFabricateValueArgumentBridge(_ member: String) throws {
        let fixture = makeSemaModule()
        fixture.types.symbolTable = fixture.symbols
        let interner = fixture.interner
        let sequenceSymbol = fixture.symbols.define(
            kind: .interface,
            name: interner.intern("Sequence"),
            fqName: ["kotlin", "sequences", "Sequence"].map(interner.intern),
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let receiverType = fixture.types.make(.classType(ClassType(
            classSymbol: sequenceSymbol,
            args: [.invariant(fixture.types.intType)],
            nullability: .nonNull
        )))
        let lowerer = CallLowerer(driver: KIRLoweringDriver(ctx: KIRLoweringContext()))
        let receiver = ExprID(rawValue: 0)
        func route(_ arity: Int) -> InternedString? {
            lowerer.unresolvedSyntheticMemberCallee(
                memberName: interner.intern(member),
                receiverExpr: receiver,
                receiverType: receiverType,
                argumentCount: arity,
                sema: fixture.ctx,
                interner: interner
            )
        }
        // These are the actual receiver-only ABI contracts. A malformed
        // unbound KIR request must not fabricate a call with extra operands.
        let valid = try #require(route(0))
        let abi = try #require(RuntimeABISpec.byName[interner.resolve(valid)])
        #expect(abi.parameters.count - (abi.parameters.last?.isThrownResult == true ? 1 : 0) == 1)
        #expect(route(1) == nil)
        #expect(route(2) == nil)
    }
}
