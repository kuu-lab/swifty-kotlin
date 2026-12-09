package struct NativeVTableRootABICandidate: Sendable {
    package let slot: Int
    package let nominalDistance: Int?
    package let symbol: SymbolID
    package let hasRecoverableABI: Bool

    package init(slot: Int, nominalDistance: Int?, symbol: SymbolID, hasRecoverableABI: Bool) {
        self.slot = slot
        self.nominalDistance = nominalDistance
        self.symbol = symbol
        self.hasRecoverableABI = hasRecoverableABI
    }
}

package enum NativeVTableRootABIPlanner {
    package static func selectionIndex(slot: Int, candidates: [NativeVTableRootABICandidate]) -> Int? {
        guard let result = LeanParser.nativeVTableRootABISelection(slot: slot, candidates: candidates) else {
            return nil
        }
        return result
    }
}

extension LeanParser {
    private static let nativeVTableRootABIEntry = featureSymbol(
        "kswiftk_lean_parser_native_vtable_root_abi", as: WordPlan.self
    )

    static func nativeVTableRootABISelection(
        slot: Int,
        candidates: [NativeVTableRootABICandidate]
    ) -> Int? {
        guard let entry = nativeVTableRootABIEntry,
              let encodedSlot = UInt64(exactly: slot),
              let encodedCandidateCount = UInt64(exactly: candidates.count)
        else { return nil }

        let (recordCount, recordCountOverflow) = candidates.count.multipliedReportingOverflow(by: 4)
        let (inputCount, inputCountOverflow) = recordCount.addingReportingOverflow(2)
        guard !recordCountOverflow, !inputCountOverflow else { return nil }

        var input = [encodedSlot, encodedCandidateCount]
        input.reserveCapacity(inputCount)
        for candidate in candidates {
            guard let candidateSlot = UInt64(exactly: candidate.slot),
                  let symbolID = UInt64(exactly: candidate.symbol.rawValue)
            else { return nil }
            let encodedDistance: UInt64
            if let distance = candidate.nominalDistance {
                guard let distance = UInt64(exactly: distance) else { return nil }
                let (distanceCode, overflow) = distance.addingReportingOverflow(1)
                guard !overflow else { return nil }
                encodedDistance = distanceCode
            } else {
                encodedDistance = 0
            }
            input.append(candidateSlot)
            input.append(encodedDistance)
            input.append(symbolID)
            input.append(candidate.hasRecoverableABI ? 1 : 0)
        }

        var output: [UInt64] = [UInt64.max]
        let wordCount = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard wordCount == 1, output[0] <= encodedCandidateCount else { return nil }
        guard output[0] > 0 else { return nil }
        return Int(exactly: output[0] - 1)
    }
}
