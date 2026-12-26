import Testing
import RuntimeABI
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceTerminalArityRoutingTests {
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
                sourceArgumentCount: arity,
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
