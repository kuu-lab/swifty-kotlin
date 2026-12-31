import Foundation

struct WhenBranchMergePlan: Equatable {
    let completingBranchIndices: [Int]
    let initializationBranchIndices: [Int]
    let includesIncomingState: Bool
    let resultIsUnit: Bool
    let initializedLocalCandidates: [Bool]
}

enum LeanWhenBranchMergePlanner {
    static func plan(
        isExhaustive: Bool,
        isStatementContext: Bool,
        branchIsNothing: [Bool],
        localInitializationEvidence: [[Bool]]
    ) -> WhenBranchMergePlan {
        precondition(localInitializationEvidence.allSatisfy { $0.count == branchIsNothing.count })

        var words: [UInt64] = [
            isExhaustive ? 1 : 0,
            isStatementContext ? 1 : 0,
            UInt64(branchIsNothing.count)
        ]
        words.append(contentsOf: branchIsNothing.map { $0 ? 0 : 1 })
        words.append(UInt64(localInitializationEvidence.count))
        for evidence in localInitializationEvidence {
            words.append(contentsOf: evidence.map { $0 ? 1 : 0 })
        }

        let branchCount = branchIsNothing.count
        let localCount = localInitializationEvidence.count
        let outputWordCount = 4 + branchCount * 2 + localCount
        guard let result = LeanParser.runScan(
            WhenBranchMergeInput(words: words),
            capacityBoost: max(0, outputWordCount - words.count)
        ), result.valid == 1 else {
            preconditionFailure("LeanWhenBranchMergePlanner did not return a valid result")
        }
        let output = result.output
        guard output.count == outputWordCount,
              output.first == UInt64(branchCount),
              output[1 + branchCount * 2 + 2] == UInt64(localCount)
        else {
            preconditionFailure("LeanWhenBranchMergePlanner returned a malformed plan")
        }

        let completingFlags = output[1 ..< 1 + branchCount]
        let initializationFlags = output[1 + branchCount ..< 1 + branchCount * 2]
        let incomingStateIndex = 1 + branchCount * 2
        let resultIsUnitIndex = incomingStateIndex + 1
        let initializedLocalsStart = resultIsUnitIndex + 2
        let allFlags = Array(completingFlags)
            + Array(initializationFlags)
            + [output[incomingStateIndex], output[resultIsUnitIndex]]
            + Array(output[initializedLocalsStart...])
        guard allFlags.allSatisfy({ $0 == 0 || $0 == 1 }) else {
            preconditionFailure("LeanWhenBranchMergePlanner returned a non-boolean decision")
        }

        return WhenBranchMergePlan(
            completingBranchIndices: completingFlags.enumerated().compactMap { index, flag in
                flag == 1 ? index : nil
            },
            initializationBranchIndices: initializationFlags.enumerated().compactMap { index, flag in
                flag == 1 ? index : nil
            },
            includesIncomingState: output[incomingStateIndex] == 1,
            resultIsUnit: output[resultIsUnitIndex] == 1,
            initializedLocalCandidates: output[initializedLocalsStart...].map { $0 == 1 }
        )
    }
}
