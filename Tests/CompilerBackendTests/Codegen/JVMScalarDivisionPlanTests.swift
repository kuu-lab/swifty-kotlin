#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct JVMScalarDivisionPlanTests {
    @Test(arguments: [
        JVMScalarDivisionPlan.Carrier.byte, .short, .int, .long, .float, .double, .unsupported,
    ], [
        JVMScalarDivisionPlan.Carrier.byte, .short, .int, .long, .float, .double, .unsupported,
    ])
    func operandCarriers(
        receiver: JVMScalarDivisionPlan.Carrier,
        argument: JVMScalarDivisionPlan.Carrier
    ) {
        let signed: [JVMScalarDivisionPlan.Carrier] = [.byte, .short, .int, .long]
        let floating: [JVMScalarDivisionPlan.Carrier] = [.float, .double]
        let bothSigned = signed.contains(receiver) && signed.contains(argument)
        let bothFloating = floating.contains(receiver) && floating.contains(argument)
        #expect(plan(.floorDiv, receiver: receiver, argument: argument) == (bothSigned ? .jdk : .unavailable))
        #expect(plan(.mod, receiver: receiver, argument: argument) == (
            bothSigned ? .jdk : (bothFloating ? .floatingModulo : .unavailable)
        ))
    }

    @Test
    func argumentShape() {
        #expect(plan(.floorDiv, label: .other) == .jdk)
        #expect(plan(.mod, label: .other) == .unavailable)
        for operation: JVMScalarDivisionPlan.Operation in [.floorDiv, .mod] {
            #expect(plan(operation, label: .named) == .unavailable)
            #expect(plan(operation, count: 0) == .unavailable)
            #expect(plan(operation, count: 2) == .unavailable)
            #expect(plan(operation, spread: true) == .unavailable)
        }
    }

    @Test
    func resolvedSymbol() {
        let builtin = JVMScalarDivisionPlan.Declaration.nonUser
        #expect(plan(.floorDiv, declaration: builtin, nameCount: 2, member: .floorDiv) == .jdk)
        #expect(plan(.floorDiv, declaration: builtin, nameCount: 3, member: .floorDiv, owner: .long) == .jdk)
        #expect(plan(.floorDiv, declaration: builtin, nameCount: 3, member: .floorDiv, owner: .int) == .unavailable)
        #expect(plan(.mod, receiver: .float, argument: .double, declaration: builtin,
                     nameCount: 3, member: .mod, owner: .float) == .floatingModulo)
        #expect(plan(.mod, declaration: builtin, nameCount: 2, member: .floorDiv) == .unavailable)
        #expect(plan(.mod, declaration: builtin, nameCount: 4, member: .mod, owner: .long) == .unavailable)
        #expect(plan(.mod, declaration: builtin, nameCount: 2, kotlinPackage: false, member: .mod) == .unavailable)
        #expect(plan(.mod, declaration: .user, nameCount: 2, member: .mod) == .unavailable)
        #expect(plan(.mod, declaration: .missing) == .unavailable)
    }

    private func plan(
        _ operation: JVMScalarDivisionPlan.Operation,
        receiver: JVMScalarDivisionPlan.Carrier = .long,
        argument: JVMScalarDivisionPlan.Carrier = .int,
        count: UInt64 = 1,
        spread: Bool = false,
        label: JVMScalarDivisionPlan.Label = .positional,
        declaration: JVMScalarDivisionPlan.Declaration = .unbound,
        nameCount: UInt64 = 0,
        kotlinPackage: Bool = true,
        member: JVMScalarDivisionPlan.Operation? = nil,
        owner: JVMScalarDivisionPlan.Carrier = .unsupported
    ) -> JVMScalarDivisionPlan {
        JVMScalarDivisionPlan(JVMScalarDivisionInput(
            operation: operation.rawValue,
            receiver: receiver.rawValue,
            argument: argument.rawValue,
            argumentCount: count,
            isSpread: spread ? 1 : 0,
            label: label.rawValue,
            declaration: declaration.rawValue,
            nameCount: nameCount,
            isKotlinPackage: kotlinPackage ? 1 : 0,
            member: member?.rawValue ?? 0,
            owner: owner.rawValue
        ))
    }
}
#endif
