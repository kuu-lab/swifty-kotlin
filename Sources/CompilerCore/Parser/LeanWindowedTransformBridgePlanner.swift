import Foundation

enum LeanWindowedTransformBridgePlanner {
    struct Plan: Equatable {
        let callableIndex: Int
        let stepArgumentIndex: Int?
        let partialWindowsArgumentIndex: Int?
        let closureArgumentIndex: Int?
    }

    enum Decision: Equatable {
        case rejected
        case accepted(Plan)
    }

    static func decision(callableFlags: [Bool]) -> Decision {
        let result = requireLeanResult(LeanParser.runScan(
            WindowedTransformBridgePlanInput(
                callableFlags: callableFlags.map { $0 ? 1 : 0 }
            )
        ))

        guard result.valid != 0 else {
            return .rejected
        }

        guard let callableIndex = Int(exactly: result.callableIndex), callableIndex > 0 else {
            preconditionFailure("Lean returned an invalid windowed callable index.")
        }

        return .accepted(Plan(
            callableIndex: callableIndex,
            stepArgumentIndex: decodeIndex(result.stepArgumentIndex),
            partialWindowsArgumentIndex: decodeIndex(result.partialWindowsArgumentIndex),
            closureArgumentIndex: decodeIndex(result.closureArgumentIndex)
        ))
    }

    private static func decodeIndex(_ value: UInt64) -> Int? {
        guard value != UInt64.max else {
            return nil
        }
        guard let index = Int(exactly: value) else {
            preconditionFailure("Lean returned an invalid windowed argument index.")
        }
        return index
    }
}
