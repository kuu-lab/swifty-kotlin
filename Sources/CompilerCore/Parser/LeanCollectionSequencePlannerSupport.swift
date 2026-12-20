import Foundation

enum LeanArrayListConstructorPlanner {
    typealias Action = LeanBindings.ArrayListConstructorPlan.Action

    struct Decision: Equatable, Sendable {
        let dropSyntheticReceiver: Bool
        let action: Action
    }

    static func authoritativeDecision(
        argumentCount: Int,
        signatureParameterCount: Int,
        hasResolvedConstructor: Bool,
        signatureParameterIsCollection: Bool,
        firstArgumentIsCollection: Bool,
        secondArgumentIsCollection: Bool
    ) -> Decision {
        guard let argumentCount = UInt64(exactly: argumentCount),
              let signatureParameterCount = UInt64(exactly: signatureParameterCount),
              let result = LeanParser.arrayListConstructorPlanDecision(
                  argumentCount: argumentCount,
                  signatureParameterCount: signatureParameterCount,
                  hasResolvedConstructor: hasResolvedConstructor,
                  signatureParameterIsCollection: signatureParameterIsCollection,
                  firstArgumentIsCollection: firstArgumentIsCollection,
                  secondArgumentIsCollection: secondArgumentIsCollection
              )
        else {
            preconditionFailure("LeanArrayListConstructorPlanner did not return a valid decision")
        }
        return Decision(dropSyntheticReceiver: result.dropSyntheticReceiver, action: result.action)
    }
}

enum LeanDestinationHOFBoundPlanner {
    enum Callee: UInt8 {
        case filterTo = 0
        case filterNotTo = 1
        case mapTo = 2
        case flatMapTo = 3
        case mapNotNullTo = 4
        case mapIndexedTo = 5
        case mapIndexedNotNullTo = 6
        case flatMapIndexedTo = 7
        case associateTo = 8
        case filterIndexedTo = 9
        case mapKeysTo = 10
        case mapValuesTo = 11

        init?(name: String) {
            switch name {
            case "filterTo": self = .filterTo
            case "filterNotTo": self = .filterNotTo
            case "mapTo": self = .mapTo
            case "flatMapTo": self = .flatMapTo
            case "mapNotNullTo": self = .mapNotNullTo
            case "mapIndexedTo": self = .mapIndexedTo
            case "mapIndexedNotNullTo": self = .mapIndexedNotNullTo
            case "flatMapIndexedTo": self = .flatMapIndexedTo
            case "associateTo": self = .associateTo
            case "filterIndexedTo": self = .filterIndexedTo
            case "mapKeysTo": self = .mapKeysTo
            case "mapValuesTo": self = .mapValuesTo
            default: return nil
            }
        }
    }

    enum Projection: UInt8 {
        case invariant = 0
        case out = 1
        case `in` = 2
        case star = 3
        case missing = 4
    }

    enum Bound: UInt8 {
        case mutableCollection = 0
        case mutableMap = 1
    }

    enum ArgumentPlan: UInt8 {
        case useProjection = 0
        case nothing = 1
        case unused = 2
    }

    struct Plan {
        let bound: Bound
        let arity: Int
        private let argument0: ArgumentPlan
        private let argument1: ArgumentPlan

        init(bound: Bound, arity: Int, argument0: ArgumentPlan, argument1: ArgumentPlan) {
            self.bound = bound
            self.arity = arity
            self.argument0 = argument0
            self.argument1 = argument1
        }

        func argument(at index: Int) -> ArgumentPlan {
            return switch index {
            case 0: argument0
            case 1: argument1
            default: .unused
            }
        }
    }

    static func plan(
        callee: Callee,
        isMapReceiver: Bool,
        argumentCount: Int,
        projection0: Projection,
        projection1: Projection
    ) -> Plan {
        let result = requireLeanResult(LeanParser.runWordBatch([DestinationHOFBoundInput(
            callee: callee.rawValue,
            isMapReceiver: isMapReceiver,
            argumentCount: UInt64(argumentCount),
            projection0: projection0.rawValue,
            projection1: projection1.rawValue
        )])?.first)
        precondition(result.valid, "Lean rejected a destination HOF bound plan")
        guard let bound = Bound(rawValue: result.bound),
              let argument0 = ArgumentPlan(rawValue: result.argument0),
              let argument1 = ArgumentPlan(rawValue: result.argument1),
              let arity = Int(exactly: result.arity)
        else {
            preconditionFailure("Lean returned an invalid destination HOF bound plan")
        }
        return Plan(bound: bound, arity: arity, argument0: argument0, argument1: argument1)
    }
}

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

public enum LeanSequencePlusMinusRewritePlanner {
    public enum Operation: UInt8, CaseIterable, Sendable {
        case plus
        case plusElement
        case minus
        case minusElement
    }

    public enum Argument: UInt8, CaseIterable, Sendable {
        case element
        case sequence
        case list
        case array
        case set
        case map
    }

    public enum Action: UInt8, CaseIterable, Sendable {
        case notApplicable
        case plusCollection
        case plusSingleElement
        case plusElement
        case minusElement
        case preserveSourceCall
    }

    public struct Plan: Equatable, Sendable {
        public let action: Action
        public let tracksSequenceResult: Bool

        fileprivate init(action: Action, tracksSequenceResult: Bool) {
            self.action = action
            self.tracksSequenceResult = tracksSequenceResult
        }
    }

    public static func decide(
        operation: Operation,
        receiverIsTracked: Bool,
        argument: Argument,
        hasResult: Bool
    ) -> Plan {
        let leanOp: LeanBindings.SequencePlusMinusOperation = switch operation {
        case .plus: .plus
        case .plusElement: .plusElement
        case .minus: .minus
        case .minusElement: .minusElement
        }
        let leanArg: LeanBindings.SequencePlusMinusArgument = switch argument {
        case .element: .element
        case .sequence: .sequence
        case .list: .list
        case .array: .array
        case .set: .set
        case .map: .map
        }
        guard let result = LeanParser.sequencePlusMinusRewriteDecision(
            operation: leanOp,
            receiverIsTracked: receiverIsTracked,
            argument: leanArg,
            hasResult: hasResult
        ) else {
            preconditionFailure("LeanSequencePlusMinusRewritePlanner did not return a valid result")
        }
        let action: Action = switch result.action {
        case .notApplicable: .notApplicable
        case .plusCollection: .plusCollection
        case .plusSingleElement: .plusSingleElement
        case .plusElement: .plusElement
        case .minusElement: .minusElement
        case .preserveSourceCall: .preserveSourceCall
        }
        return Plan(action: action, tracksSequenceResult: result.tracksSequenceResult)
    }
}

enum LeanSourceBackedFlatMapOverloadPlanner {
    enum Family {
        case sequence
        case iterable

        var word: UInt64 {
            switch self {
            case .sequence: 0
            case .iterable: 1
            }
        }
    }

    struct Candidate {
        let symbol: SymbolID
        let isFunction: Bool
        let isSourceBacked: Bool
        let hasSignature: Bool
        let parameterCount: Int
        let hasReceiver: Bool
        let receiverIsIterable: Bool
        let hasTransformFunction: Bool
        let transformReturnsSequence: Bool
    }

    static func select(
        family: Family,
        lambdaReturnsSequence: Bool,
        candidates: [Candidate]
    ) -> SymbolID? {
        var input: [UInt64] = [family.word, lambdaReturnsSequence ? 1 : 0, UInt64(candidates.count)]
        input.reserveCapacity(3 + candidates.count * 8)
        for candidate in candidates {
            input.append(candidate.isFunction ? 1 : 0)
            input.append(candidate.isSourceBacked ? 1 : 0)
            input.append(candidate.hasSignature ? 1 : 0)
            input.append(UInt64(candidate.parameterCount))
            input.append(candidate.hasReceiver ? 1 : 0)
            input.append(candidate.receiverIsIterable ? 1 : 0)
            input.append(candidate.hasTransformFunction ? 1 : 0)
            input.append(candidate.transformReturnsSequence ? 1 : 0)
        }
        let selected = requireLeanResult(LeanParser.sourceBackedFlatMapOverload(input))
        guard selected != UInt64.max else { return nil }
        guard let index = Int(exactly: selected), candidates.indices.contains(index) else {
            preconditionFailure("Lean selected an invalid source-backed flatMap overload index")
        }
        return candidates[index].symbol
    }
}

public enum LeanFlatStringArgumentPlanner {
    public enum Slot: Equatable {
        case single(Int)
        case field(Int, Int)
    }

    public static func expansionPlan(isString: [Bool]) -> [Slot]? {
        guard let planned = authoritativePlan(isString) else {
            preconditionFailure("LeanFlatStringArgumentPlanner did not return a valid result")
        }
        return planned
    }

    private static func authoritativePlan(_ isString: [Bool]) -> [Slot]? {
        var input: [UInt64] = [UInt64(isString.count)]
        for flag in isString { input.append(flag ? 1 : 0) }
        guard let scanResult = LeanParser.runScan(FlatStringArgumentInput(words: input)),
              scanResult.valid != 0, !scanResult.output.isEmpty
        else { return nil }
        let output = scanResult.output
        let count = Int(output[0])
        guard output.count == 1 + count * 3 else { return nil }
        var slots: [Slot] = []
        for index in 0 ..< count {
            let base = 1 + index * 3
            switch output[base] {
            case 1 where output[base + 2] == 0:
                slots.append(.single(Int(output[base + 1])))
            case 4:
                slots.append(.field(Int(output[base + 1]), Int(output[base + 2])))
            default:
                return nil
            }
        }
        return slots
    }
}

public enum LeanFlatStringReturnPlanner {
    public enum Decision: Equatable {
        case aggregate
        case bridged
        case failure
    }

    public static func decide(resultIsAggregate: Bool, bridgeable: Bool) -> Decision {
        if let mode = LeanParser.flatStringReturnMode(resultIsAggregate: resultIsAggregate, bridgeable: bridgeable) {
            return switch mode {
            case .aggregate: .aggregate
            case .bridged: .bridged
            case .failure: .failure
            }
        }
        preconditionFailure("LeanFlatStringReturnPlanner did not return a valid result")
    }
}
