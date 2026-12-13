extension LeanParser {
    enum DeflateBitOperation: UInt8 {
        case peek = 0
        case read = 1
        case consume = 2
        case seek = 3
    }

    struct DeflateBitState: Equatable {
        var index = 0
        var count = 0
        var buffer: UInt64 = 0
    }

    // Output words are the slice-relative index, buffered bit count, and LSB-first buffer.
    private typealias DeflateBitScan = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt64>, Int, Int, UInt64, UInt8, Int
    ) -> UInt64

    private static let deflateBitReaderEntry = featureSymbol(
        "kswiftk_lean_parser_deflate_bit_reader", as: DeflateBitScan.self
    )

    static func scanDeflateBits(
        _ operation: DeflateBitOperation, _ argument: Int,
        bytes: ArraySlice<UInt8>, state: inout DeflateBitState
    ) throws -> Int? {
        guard let entry = deflateBitReaderEntry else {
            throw KlibFormatError.unavailableDeflateBitReader
        }
        return try withUnsafeTemporaryAllocation(of: UInt64.self, capacity: 3) { output in
            let value = bytes.withUnsafeBufferPointer { input in
                entry(input.baseAddress, input.count, output.baseAddress!, state.index, state.count,
                      state.buffer, operation.rawValue, argument)
            }
            // EOF still writes the partially refilled state. A bridge failure writes no usable state.
            guard value != UInt64.max - 1 else {
                throw KlibFormatError.unavailableDeflateBitReader
            }
            state = DeflateBitState(index: Int(output[0]), count: Int(output[1]), buffer: output[2])
            return value == UInt64.max ? nil : Int(value)
        }
    }
}
