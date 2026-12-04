import Foundation

extension LeanParser {
    enum KlibBackReferenceCopyResult: Equatable {
        case success([UInt8])
        case distanceExceedsOutput
        case outputLimit
    }

    private typealias KlibBackReferenceCopy = @convention(c) (
        UnsafePointer<UInt8>?, Int, UInt64, UInt64, UInt64,
        UnsafeMutablePointer<UInt64>?, Int
    ) -> UInt64

    private static let klibBackReferenceCopyEntry = featureSymbol(
        "kswiftk_lean_parser_klib_backref_copy", as: KlibBackReferenceCopy.self
    )

    /// Copies one decoded DEFLATE backward reference through Lean. The output
    /// buffer remains owned by Swift and is read only during this synchronous
    /// call; Lean returns the newly copied bytes as small integer cells.
    static func klibBackReferenceCopy(
        output: [UInt8],
        length: Int,
        distance: Int,
        outputRemaining: Int
    ) -> KlibBackReferenceCopyResult? {
        guard let copy = klibBackReferenceCopyEntry,
              length >= 0, distance >= 0, outputRemaining >= 0,
              let lengthWord = UInt64(exactly: length),
              let distanceWord = UInt64(exactly: distance),
              let remainingWord = UInt64(exactly: outputRemaining)
        else { return nil }
        let capacity = length + 2
        var cells = [UInt64](repeating: UInt64.max, count: max(1, capacity))
        let written = output.withUnsafeBufferPointer { outputBuffer in
            cells.withUnsafeMutableBufferPointer { outputCells in
                copy(
                    outputBuffer.baseAddress,
                    outputBuffer.count,
                    lengthWord,
                    distanceWord,
                    remainingWord,
                    outputCells.baseAddress,
                    outputCells.count
                )
            }
        }
        guard written != UInt64.max, written <= UInt64(capacity), written > 0 else { return nil }
        let writtenCount = Int(written)
        switch cells[0] {
        case 0:
            guard writtenCount >= 2,
                  let copiedCount = Int(exactly: cells[1]),
                  copiedCount == length,
                  writtenCount == copiedCount + 2
            else { return nil }
            var copied: [UInt8] = []
            copied.reserveCapacity(copiedCount)
            for index in 2 ..< writtenCount {
                guard let byte = UInt8(exactly: cells[index]) else { return nil }
                copied.append(byte)
            }
            return .success(copied)
        case 1 where writtenCount == 1:
            return .distanceExceedsOutput
        case 2 where writtenCount == 1:
            return .outputLimit
        default:
            return nil
        }
    }
}
