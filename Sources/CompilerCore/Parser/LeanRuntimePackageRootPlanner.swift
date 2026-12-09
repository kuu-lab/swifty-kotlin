public enum LeanRuntimePackageRootPlanner {
    public enum Origin: UInt64, Equatable {
        case executable = 0
        case buildTimeSource = 1
        case explicitOverride = 2
    }

    public enum Status: UInt64, Equatable {
        case noPackageFound = 0
        case verified = 1
        case rejected = 2
    }

    public struct Candidate: Equatable {
        public let origin: Origin
        public let status: Status

        public init(origin: Origin, status: Status) {
            self.origin = origin
            self.status = status
        }
    }

    public enum Decision: Equatable {
        case noCandidate
        case selected(Int)
        case firstRejection(Int)
        case explicitNotFound
        case explicitAccepted(Int)
        case explicitRejected(Int)
    }

    public static func searchOrder(includeExecutable: Bool) -> [Origin] {
        let result = requireLeanResult(
            LeanParser.runtimePackageRootPlan(
                [0, includeExecutable ? 1 : 0],
                outputCapacity: 3
            )
        )
        guard let count = result.first, count == UInt64(result.count - 1) else {
            preconditionFailure("Lean runtime package root search order is invalid")
        }
        let origins = result.dropFirst().compactMap(Origin.init(rawValue:))
        guard origins.count == Int(count), origins.allSatisfy({ $0 != .explicitOverride }) else {
            preconditionFailure("Lean runtime package root search order contains an invalid origin")
        }
        return origins
    }

    public static func select(isOverride: Bool, candidates: [Candidate]) -> Decision {
        var input: [UInt64] = [1, isOverride ? 1 : 0, UInt64(candidates.count)]
        input.reserveCapacity(3 + candidates.count * 2)
        for candidate in candidates {
            input.append(candidate.origin.rawValue)
            input.append(candidate.status.rawValue)
        }
        let result = requireLeanResult(
            LeanParser.runtimePackageRootPlan(input, outputCapacity: 2)
        )
        guard result.count == 2, let index = Int(exactly: result[1]) else {
            preconditionFailure("Lean runtime package root selection is invalid")
        }
        switch result[0] {
        case 0: return .noCandidate
        case 1: return .selected(index)
        case 2: return .firstRejection(index)
        case 3: return .explicitNotFound
        case 4: return .explicitAccepted(index)
        case 5: return .explicitRejected(index)
        default: preconditionFailure("Lean runtime package root selection returned an unknown decision")
        }
    }
}
