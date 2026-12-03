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
        guard let entry = forHeaderBoundaryEntry, !input.isEmpty else { return nil }
        var output = Array(repeating: UInt64.max, count: input.count + 3)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        let writtenCount = Int(count)
        guard writtenCount >= 3, writtenCount <= output.count,
              let stop = ForHeaderBoundaryScan.Stop(rawValue: output[0])
        else { return nil }
        let commaCount = Int(output[2])
        guard writtenCount == 3 + commaCount else { return nil }
        return ForHeaderBoundaryScan(
            stop: stop,
            stopOffset: Int(output[1]),
            commaOffsets: output[3..<(3 + commaCount)].map { Int($0) }
        )
    }
}
