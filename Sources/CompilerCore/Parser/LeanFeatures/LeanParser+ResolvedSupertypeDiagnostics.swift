import Foundation

struct ResolvedSupertypeDiagnosticPlan: Equatable {
    let candidateIndex: Int
    let diagnosticKind: UInt8
    let rangeStart: Int
    let rangeEnd: Int
}

extension LeanParser {
    static func resolvedSupertypeDiagnostics(
        declarationKind: UInt8,
        bytes: [UInt8],
        candidateCount: Int
    ) -> [ResolvedSupertypeDiagnosticPlan]? {
        guard candidateCount >= 0,
              candidateCount <= 4_096,
              candidateCount <= Int.max / 17,
              bytes.count == candidateCount * 17,
              let result = runScan(ResolvedSupertypeDiagnosticsInput(
                  bytes: bytes,
                  declarationKind: UInt64(declarationKind),
                  candidateCount: UInt64(candidateCount)
              ), capacityBoost: candidateCount * 4)
        else {
            return nil
        }
        guard result.valid,
              result.diagnosticCount <= UInt64(candidateCount),
              result.words.count == Int(result.diagnosticCount) * 4
        else {
            return nil
        }

        var plan: [ResolvedSupertypeDiagnosticPlan] = []
        plan.reserveCapacity(Int(result.diagnosticCount))
        var previousIndex: UInt64?
        for offset in 0 ..< Int(result.diagnosticCount) {
            let base = offset * 4
            let indexWord = result.words[base]
            let kindWord = result.words[base + 1]
            let startWord = result.words[base + 2]
            let endWord = result.words[base + 3]
            guard indexWord < UInt64(candidateCount),
                  previousIndex.map({ indexWord > $0 }) ?? true,
                  kindWord == 1 || kindWord == 2,
                  startWord <= UInt64(Int.max),
                  endWord <= UInt64(Int.max),
                  startWord <= endWord
            else {
                return nil
            }
            let candidateIndex = Int(indexWord)
            plan.append(ResolvedSupertypeDiagnosticPlan(
                candidateIndex: candidateIndex,
                diagnosticKind: UInt8(kindWord),
                rangeStart: Int(startWord),
                rangeEnd: Int(endWord)
            ))
            previousIndex = indexWord
        }
        return plan
    }
}
