import Foundation

struct ForHeaderBoundaryScan {
    enum Stop: UInt64 {
        case eof = 0
        case inKeyword = 1
        case rparen = 2
    }

    let stop: Stop
    let stopOffset: Int
    let commaOffsets: [Int]
}

extension LeanParser {
    private static let forHeaderBoundaryEntry = featureSymbol(
        "kswiftk_lean_parser_for_header_boundary", as: ForHeaderBoundaryPlan.self
    )

    private typealias ForHeaderBoundaryPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    /// Runs the Lean `for` header boundary scan.
    /// Input is `[count, tokenWord...]`; output contains the boundary and all outer comma offsets.
    static func forHeaderBoundary(_ input: [UInt64]) -> ForHeaderBoundaryScan? {
        guard !input.isEmpty else { return nil }
        let tokens = Array(input.dropFirst())
        guard let result = runScan(
            ForHeaderBoundaryInput(tokens: tokens),
            capacityBoost: tokens.count + 3
        ), let stop = ForHeaderBoundaryScan.Stop(rawValue: result.stopCode) else { return nil }
        return ForHeaderBoundaryScan(
            stop: stop,
            stopOffset: Int(result.stopOffset),
            commaOffsets: result.commas.map { Int($0) }
        )
    }
}
