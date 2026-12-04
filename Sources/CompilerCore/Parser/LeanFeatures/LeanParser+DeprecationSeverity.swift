import Foundation

extension LeanParser {
    static func deprecationSeverity(
        apiVersion: UInt64,
        explicitLevel: UInt64,
        thresholdsPresent: UInt64,
        warningSince: UInt64,
        errorSince: UInt64,
        hiddenSince: UInt64
    ) -> UInt64? {
        guard let result = runScan(DeprecationSeverityInput(
            apiVersion: apiVersion,
            explicitLevel: explicitLevel,
            thresholdsPresent: thresholdsPresent,
            warningSince: warningSince,
            errorSince: errorSince,
            hiddenSince: hiddenSince
        ), capacityBoost: 1), result.words.count == 1, result.words[0] <= 3 else { return nil }
        return result.words[0]
    }
}
