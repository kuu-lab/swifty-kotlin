import Foundation

enum LeanSequenceBuilderCallRewritePlanner {
    enum CallKind: UInt64 {
        case other = 0
        case sequenceBuild = 1
        case iteratorBuild = 2
        case sequenceYield = 3
        case sequenceYieldAll = 4
    }

    enum Action: UInt64 {
        case none = 0
        case markSequenceBuild = 1
        case markIteratorBuild = 2
        case sequenceYield = 3
        case sequenceYieldAll = 4
    }

    struct Input {
        let callKind: CallKind
        let argumentCount: Int
        let actualFQName: [InternedString]
        let expectedFQName: [InternedString]
        let isSuspend: Bool
        let canBoxYieldValue: Bool
    }

    struct Plan {
        let action: Action
        let boxYieldValue: Bool
        let canThrow: Bool
    }

    static func plan(_ input: Input) -> Plan {
        func rawID(_ value: InternedString) -> UInt64 {
            UInt64(UInt32(bitPattern: value.rawValue))
        }

        func component(_ values: [InternedString], at index: Int) -> UInt64 {
            values.indices.contains(index) ? rawID(values[index]) : 0
        }

        let request = SequenceBuilderCallRewritePlanInput(
            callKind: input.callKind.rawValue,
            argumentCount: UInt64(max(0, input.argumentCount)),
            fqNameCount: UInt64(input.actualFQName.count),
            fqName0: component(input.actualFQName, at: 0),
            fqName1: component(input.actualFQName, at: 1),
            fqName2: component(input.actualFQName, at: 2),
            fqName3: component(input.actualFQName, at: 3),
            expectedFQName0: component(input.expectedFQName, at: 0),
            expectedFQName1: component(input.expectedFQName, at: 1),
            expectedFQName2: component(input.expectedFQName, at: 2),
            expectedFQName3: component(input.expectedFQName, at: 3),
            isSuspend: input.isSuspend,
            canBoxYieldValue: input.canBoxYieldValue
        )
        guard let result = try? LeanParser.wordTransport?.call(request),
              let action = Action(rawValue: result.action)
        else {
            preconditionFailure("LeanSequenceBuilderCallRewritePlanner did not return a valid plan")
        }
        return Plan(action: action, boxYieldValue: result.boxYieldValue, canThrow: result.canThrow)
    }
}
