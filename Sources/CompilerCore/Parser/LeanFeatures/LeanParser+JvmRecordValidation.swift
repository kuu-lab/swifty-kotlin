import Foundation

extension LeanParser {
    /// Decodes `[diagnosticCount, kind, target, ...]` from the generated Lean
    /// @JvmRecord validation planner.
    static func jvmRecordValidationDiagnostics(
        bytes: [UInt8],
        paramCount: Int,
        superCount: Int,
        propertyCount: Int
    ) -> [(kind: Int, target: Int)]? {
        let maximumDiagnostics = 1 + paramCount * 2 + superCount + propertyCount
        guard let result = runScan(JvmRecordValidationInput(
            bytes: bytes,
            paramCount: UInt64(paramCount),
            superCount: UInt64(superCount),
            propertyCount: UInt64(propertyCount)
        ), capacityBoost: maximumDiagnostics * 2 + 2), let countWord = result.words.first,
              countWord <= UInt64(Int.max)
        else { return nil }
        let count = Int(countWord)
        guard result.words.count == count * 2 + 1 else { return nil }
        var diagnostics: [(kind: Int, target: Int)] = []
        diagnostics.reserveCapacity(count)
        for index in 0 ..< count {
            let kindWord = result.words[index * 2 + 1]
            let targetWord = result.words[index * 2 + 2]
            guard kindWord <= UInt64(Int.max), targetWord <= UInt64(Int.max) else { return nil }
            diagnostics.append((kind: Int(kindWord), target: Int(targetWord)))
        }
        return diagnostics
    }
}
