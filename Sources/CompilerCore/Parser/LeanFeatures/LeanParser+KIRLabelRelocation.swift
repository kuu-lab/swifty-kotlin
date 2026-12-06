import Foundation

extension LeanParser {
    static func kirRelocatedLabelTargets(
        rows: [UInt64], hasExistingMax: Bool, existingMaxBits: UInt64, rowCount: Int
    ) -> [UInt64]? {
        guard let result = runScan(KIRLabelRelocationScanInput(
            rows: rows, hasExistingMax: hasExistingMax, existingMax: existingMaxBits
        )), result.valid, result.targets.count == rowCount else { return nil }
        return result.targets
    }
}
