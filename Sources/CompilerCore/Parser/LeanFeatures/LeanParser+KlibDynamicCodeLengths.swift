import Foundation

extension LeanParser {
    enum KlibDynamicCodeLengthExpansion: Equatable {
        case success([Int])
        case repeatWithNoPreviousLength
        case repeatOverflow
        case zeroOverflow
        case invalidSymbol(Int)
    }

    static func klibDynamicCodeLengthExpansion(
        targetCount: Int,
        position: Int,
        previousLength: Int,
        symbol: Int,
        extraBits: Int
    ) -> KlibDynamicCodeLengthExpansion? {
        guard let result = runScan(KlibDynamicCodeLengthsInput(
            target: UInt64(bitPattern: Int64(targetCount)),
            position: UInt64(bitPattern: Int64(position)),
            previous: UInt64(bitPattern: Int64(previousLength)),
            symbol: UInt64(bitPattern: Int64(symbol)),
            extra: UInt64(bitPattern: Int64(extraBits))
        ), capacityBoost: 140) else { return nil }
        let output = result.output
        guard !output.isEmpty else { return nil }
        func integer(at index: Int) -> Int? {
            guard output[index] <= UInt64(Int.max) else { return nil }
            return Int(output[index])
        }
        switch output[0] {
        case 0:
            guard output.count >= 2, let count = integer(at: 1), count + 2 == output.count else { return nil }
            var appended: [Int] = []
            appended.reserveCapacity(count)
            for index in 2 ..< output.count {
                guard let value = integer(at: index) else { return nil }
                appended.append(value)
            }
            return .success(appended)
        case 1 where output.count == 1:
            return .repeatWithNoPreviousLength
        case 2 where output.count == 1:
            return .repeatOverflow
        case 3 where output.count == 1:
            return .zeroOverflow
        case 4 where output.count == 2:
            guard let symbol = integer(at: 1) else { return nil }
            return .invalidSymbol(symbol)
        default:
            return nil
        }
    }
}
