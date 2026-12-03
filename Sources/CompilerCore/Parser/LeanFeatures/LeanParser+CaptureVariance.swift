import Foundation

extension LeanParser {
    private typealias CaptureVarianceCompose = @convention(c) (UInt64) -> UInt64

    private static let captureVarianceComposeEntry = featureSymbol(
        "kswiftk_lean_parser_capture_variance_compose", as: CaptureVarianceCompose.self
    )

    static func captureVarianceComposition(flags: UInt64) -> UInt64? {
        guard let compose = captureVarianceComposeEntry else { return nil }
        let result = compose(flags)
        guard result != UInt64.max else { return nil }
        return result
    }
}
