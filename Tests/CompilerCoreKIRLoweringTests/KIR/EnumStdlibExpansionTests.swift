@testable import CompilerCore
import Testing

@Suite(.serialized)
struct EnumStdlibExpansionTests {
    @Test
    func plansCollectionsForConcreteEnumTypesAndExactArities() {
        #expect(plan(kind: 1, argumentCount: 0) == .enumValues)
        #expect(plan(kind: 2, argumentCount: 0) == .enumEntries)
        #expect(plan(kind: 1, argumentCount: 1) == .none)
        #expect(plan(kind: 2, argumentCount: 1) == .none)
        #expect(plan(kind: 0, argumentCount: 0) == .none)
        #expect(plan(kind: 1, argumentCount: 0, concreteEnumTypeArgument: 0) == .none)
    }

    @Test
    func selectsTheValueOfTargetFromCompanionAvailability() {
        #expect(plan(
            kind: 3,
            argumentCount: 1,
            hasCompanionTarget: 1,
            companionValueOfTarget: 1,
            enumValueOfTarget: 1
        ) == .enumValueOf(target: .companion))
        #expect(plan(
            kind: 3,
            argumentCount: 1,
            hasCompanionTarget: 1,
            companionValueOfTarget: 0,
            enumValueOfTarget: 1
        ) == .none)
        #expect(plan(
            kind: 3,
            argumentCount: 1,
            hasCompanionTarget: 0,
            companionValueOfTarget: 0,
            enumValueOfTarget: 1
        ) == .enumValueOf(target: .enumType))
        #expect(plan(kind: 3, argumentCount: 0, enumValueOfTarget: 1) == .none)
        #expect(plan(kind: 3, argumentCount: 1) == .none)
    }

    private func plan(
        kind: UInt8,
        argumentCount: UInt64,
        concreteEnumTypeArgument: UInt8 = 1,
        hasCompanionTarget: UInt8 = 0,
        companionValueOfTarget: UInt8 = 0,
        enumValueOfTarget: UInt8 = 0
    ) -> EnumStdlibExpansionPlan {
        LeanParser.enumStdlibExpansionPlan(EnumStdlibExpansionInput(
            stdlibKind: kind,
            argumentCount: argumentCount,
            concreteEnumTypeArgument: concreteEnumTypeArgument != 0,
            hasCompanionTarget: hasCompanionTarget != 0,
            companionValueOfTarget: companionValueOfTarget != 0,
            enumValueOfTarget: enumValueOfTarget != 0
        ))
    }
}
