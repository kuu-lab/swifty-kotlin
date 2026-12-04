import Foundation

extension LeanParser {
    enum KlibDynamicCodeLengthExpansion: Equatable {
        case success([Int])
        case repeatWithNoPreviousLength
        case repeatOverflow
        case zeroOverflow
        case invalidSymbol(Int)
    }

    private static let klibDynamicCodeLengthEntry = featureSymbol(
        "kswiftk_lean_parser_klib_dynamic_code_length", as: WordPlan.self
    )

    /// Expands one decoded DEFLATE dynamic code-length token through Lean.
    /// `position` is the number of lengths already produced; `previousLength`
    /// is the preceding length when `position > 0`.
    static func klibDynamicCodeLengthExpansion(
        targetCount: Int,
        position: Int,
        previousLength: Int,
        symbol: Int,
        extraBits: Int
    ) -> KlibDynamicCodeLengthExpansion? {
        guard let plan = klibDynamicCodeLengthEntry else { return nil }
        let input = [targetCount, position, previousLength, symbol, extraBits].map {
            UInt64(bitPattern: Int64($0))
        }
        var output = [UInt64](repeating: 0, count: 140)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                plan(inputBuffer.baseAddress!, input.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written <= UInt64(output.count), written > 0 else { return nil }
        let writtenCount = Int(written)
        func integer(at index: Int) -> Int? {
            guard output[index] <= UInt64(Int.max) else { return nil }
            return Int(output[index])
        }
        switch output[0] {
        case 0:
            guard writtenCount >= 2, let count = integer(at: 1), count + 2 == writtenCount else { return nil }
            var appended: [Int] = []
            appended.reserveCapacity(count)
            for index in 2 ..< writtenCount {
                guard let value = integer(at: index) else { return nil }
                appended.append(value)
            }
            return .success(appended)
        case 1 where writtenCount == 1:
            return .repeatWithNoPreviousLength
        case 2 where writtenCount == 1:
            return .repeatOverflow
        case 3 where writtenCount == 1:
            return .zeroOverflow
        case 4 where writtenCount == 2:
            guard let symbol = integer(at: 1) else { return nil }
            return .invalidSymbol(symbol)
        default:
            return nil
        }
    }
}
