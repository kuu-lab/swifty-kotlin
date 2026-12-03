@testable import CompilerCore
import Testing

@Suite
struct SerializerMaskPlannerTests {
    private func plan(count: Int, defaults: [Bool]) -> JVMSerializationPlan {
        let elements = (0 ..< count).map { index in
            JVMSerialElement(
                propertyName: "p\(index)",
                serialName: "p\(index)",
                kind: .int,
                isNullable: false,
                defaultValue: defaults[index] ? .null : nil
            )
        }
        return JVMSerializationPlan(
            serialName: "Example",
            elements: elements,
            serializerSymbol: SymbolID(rawValue: 1),
            companionSymbol: SymbolID(rawValue: 2),
            companionIsSynthetic: true
        )
    }

    private func swiftMasks(_ plan: JVMSerializationPlan) -> (all: Int32, optional: Int32, required: Int32) {
        (plan.allMask, plan.optionalMask, plan.allMask & ~plan.optionalMask)
    }

    @Test
    func leanMasksMatchSwiftFallbackExhaustivelyForSmallCounts() {
        for count in 0 ... 5 {
            for bits in 0 ..< (1 << max(count, 1)) {
                let defaults = (0 ..< max(count, 1)).map { (bits >> $0) & 1 == 1 }
                let plan = plan(count: count, defaults: defaults)
                let lean = plan.leanMasks
                let swift = swiftMasks(plan)
                #expect(lean.all == swift.all)
                #expect(lean.optional == swift.optional)
                #expect(lean.required == swift.required)
            }
        }
    }

    @Test
    func boundariesZeroOneAndThirtyOneElements() {
        let zero = plan(count: 0, defaults: []).leanMasks
        #expect(zero.all == 0 && zero.optional == 0 && zero.required == 0)
        let oneRequired = plan(count: 1, defaults: [false]).leanMasks
        #expect(oneRequired.all == 1 && oneRequired.optional == 0 && oneRequired.required == 1)
        let oneOptional = plan(count: 1, defaults: [true]).leanMasks
        #expect(oneOptional.all == 1 && oneOptional.optional == 1 && oneOptional.required == 0)
        let thirtyOne = plan(count: 31, defaults: (0 ..< 31).map { $0 % 2 == 0 }).leanMasks
        #expect(thirtyOne.all == 0x7FFF_FFFF)
        #expect(thirtyOne.optional == 0x5555_5555)
        #expect(thirtyOne.required == 0x2AAA_AAAA)
        #expect(thirtyOne.optional & thirtyOne.required == 0)
        #expect(thirtyOne.optional &+ thirtyOne.required == thirtyOne.all)
    }

    @Test
    func allRequiredAndAllOptionalCoverage() {
        let allRequired = plan(count: 7, defaults: [Bool](repeating: false, count: 7)).leanMasks
        #expect(allRequired.optional == 0 && allRequired.required == allRequired.all)
        let allOptional = plan(count: 7, defaults: [Bool](repeating: true, count: 7)).leanMasks
        #expect(allOptional.optional == allOptional.all && allOptional.required == 0)
    }
}
