import Foundation

extension LeanParser {
    private typealias InlineThrowRouteEntry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    private static let inlineThrowRouteEntry = featureSymbol(
        "kswiftk_lean_parser_inline_throw_route", as: InlineThrowRouteEntry.self
    )

    /// Input: count then per-instruction kind tag. Output: per-instruction action (0 pass / 1 routeCall / 2 routeRethrow).
    static func inlineThrowRoute(kinds: [UInt64]) -> [UInt64]? {
        guard let entry = inlineThrowRouteEntry else { return nil }
        var input = [UInt64(kinds.count)] + kinds
        var output = [UInt64](repeating: 0, count: kinds.count)
        let written = input.withUnsafeBufferPointer { inBuf in
            output.withUnsafeMutableBufferPointer { outBuf in
                entry(inBuf.baseAddress, input.count, outBuf.baseAddress, kinds.count)
            }
        }
        guard written == UInt64(kinds.count) else { return nil }
        return output
    }
}
