import Foundation

extension LeanParser {
    /// One extension candidate row for the Lean shadow filter. Every compared
    /// signature component is an opaque equality token interned by the caller;
    /// the filter only tests components for equality, so the token values
    /// themselves carry no meaning beyond consistent assignment.
    struct ExtensionShadowCandidateRow: Equatable {
        let id: UInt64
        let fqName: UInt64
        let receiver: UInt64
        let params: UInt64
        let returnType: UInt64
        let typeParamArity: UInt64
        let isSuspend: Bool
        let isBundled: Bool
        let signaturePresent: Bool
    }

    private static let extensionShadowRowWidth = 9

    /// Runs the Lean extension shadow filter and returns the surviving
    /// candidate positions in ascending input order. Returns nil when the
    /// binding is unavailable or the transport output fails validation.
    static func shadowFilteredExtensionSurvivorIndices(
        rows: [ExtensionShadowCandidateRow]
    ) -> [Int]? {
        var words: [UInt64] = []
        words.reserveCapacity(rows.count * extensionShadowRowWidth)
        for row in rows {
            words.append(row.id)
            words.append(row.fqName)
            words.append(row.receiver)
            words.append(row.params)
            words.append(row.returnType)
            words.append(row.typeParamArity)
            words.append(row.isSuspend ? 1 : 0)
            words.append(row.isBundled ? 1 : 0)
            words.append(row.signaturePresent ? 1 : 0)
        }
        guard let result = runScan(ExtensionShadowFilterScanInput(words: words)),
              result.valid != 0,
              result.indices.count <= rows.count
        else { return nil }
        var survivors: [Int] = []
        survivors.reserveCapacity(result.indices.count)
        var previous = -1
        for word in result.indices {
            guard let index = Int(exactly: word), index >= 0, index < rows.count, index > previous else {
                return nil
            }
            previous = index
            survivors.append(index)
        }
        return survivors
    }
}
