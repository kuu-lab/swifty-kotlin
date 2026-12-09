import Foundation

public struct LeanNativeAssignmentTargetPlan: Sendable {
    public let targetsByInstruction: [[KIRExprID]]
    public let firstSeenTargets: [KIRExprID]
}

public enum LeanNativeAssignmentTargetPlanner {
    public static func plan(_ body: [KIRInstruction]) -> LeanNativeAssignmentTargetPlan {
        let (recordCount, overflow) = body.count.multipliedReportingOverflow(by: 3)
        guard !overflow, recordCount < Int.max else {
            preconditionFailure("Native assignment-target input is too large")
        }

        var input: [UInt64] = [UInt64(body.count)]
        input.reserveCapacity(recordCount + 1)
        for instruction in body {
            switch instruction {
            case let .constValue(result, _),
                 let .binary(_, _, _, result),
                 let .unary(_, _, result),
                 let .nullAssert(_, result),
                 let .loadGlobal(result, _):
                input.append(1)
                input.append(encode(result))
                input.append(.max)
            case let .call(_, _, _, result, _, thrownResult, _, _):
                input.append(2)
                input.append(encode(result))
                input.append(encode(thrownResult))
            case let .virtualCall(_, _, _, _, result, _, thrownResult, _):
                input.append(4)
                input.append(encode(result))
                input.append(encode(thrownResult))
            case let .copy(_, to):
                input.append(3)
                input.append(encode(to))
                input.append(.max)
            case .nop, .beginBlock, .endBlock, .label, .jump, .jumpIfEqual,
                 .jumpIfNotNull, .storeGlobal, .rethrow, .returnIfEqual, .returnUnit,
                 .returnValue, .nonLocalReturn, .beginNonLocalReturnScope,
                 .endNonLocalReturnScope, .resumeNonLocalReturn, .beginFinallyCleanup,
                 .endFinallyCleanup, .beginFinallyGuard, .endFinallyGuard:
                input.append(0)
                input.append(.max)
                input.append(.max)
            }
        }

        let (expandedOutputCapacity, expandedOutputOverflow) = body.count.multipliedReportingOverflow(by: 5)
        guard !expandedOutputOverflow,
              expandedOutputCapacity <= Int.max - 2,
              let output = LeanParser.nativeAssignmentTargets(
                  input, outputCapacity: expandedOutputCapacity + 2
              ),
              output.count >= 2,
              output[0] == UInt64(body.count)
        else {
            preconditionFailure("Lean native assignment-target planner is unavailable or rejected its input")
        }

        var offset = 1
        var targetsByInstruction: [[KIRExprID]] = []
        targetsByInstruction.reserveCapacity(body.count)
        for _ in body {
            guard offset < output.count else {
                preconditionFailure("Lean native assignment-target plan ended inside its instruction table")
            }
            let count = Int(output[offset])
            offset += 1
            guard count <= 2, count <= output.count - offset else {
                preconditionFailure("Lean native assignment-target plan has an invalid instruction row")
            }
            let row = output[offset ..< offset + count].compactMap(decode)
            guard row.count == count else {
                preconditionFailure("Lean native assignment-target plan contains an invalid expression ID")
            }
            targetsByInstruction.append(row)
            offset += count
        }

        guard offset < output.count else {
            preconditionFailure("Lean native assignment-target plan is missing its first-seen table")
        }
        let firstSeenCount = Int(output[offset])
        offset += 1
        guard firstSeenCount <= output.count - offset else {
            preconditionFailure("Lean native assignment-target plan has an invalid first-seen table")
        }
        let firstSeenTargets = output[offset ..< offset + firstSeenCount].compactMap(decode)
        guard firstSeenTargets.count == firstSeenCount, offset + firstSeenCount == output.count else {
            preconditionFailure("Lean native assignment-target plan has trailing or invalid words")
        }
        return LeanNativeAssignmentTargetPlan(
            targetsByInstruction: targetsByInstruction,
            firstSeenTargets: firstSeenTargets
        )
    }

    private static func encode(_ id: KIRExprID?) -> UInt64 {
        guard let id else { return .max }
        return UInt64(UInt32(bitPattern: id.rawValue))
    }

    private static func encode(_ id: KIRExprID) -> UInt64 {
        UInt64(UInt32(bitPattern: id.rawValue))
    }

    private static func decode(_ word: UInt64) -> KIRExprID? {
        guard word <= UInt64(UInt32.max) else { return nil }
        return KIRExprID(rawValue: Int32(bitPattern: UInt32(word)))
    }
}
