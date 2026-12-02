enum LeanBatchCall {
    typealias EntryPoint = @convention(c) (
        UInt32, UnsafePointer<UInt64>?, UInt, UnsafeMutablePointer<UInt64>?, UInt, UnsafeMutablePointer<UInt>
    ) -> Int32

    enum Failure: Int32, Error {
        case unsupportedVersion = 1
        case invalidBuffer = 2
        case inputOutOfBounds = 3
        case outputTooSmall = 4
        case leanFailure = 5
        case runtimeUnavailable = 6

        case invalidResponse = -1
        case missingEntryPoint = -2
    }

    static let abiVersion: UInt32 = 1

    static func invoke(
        _ entryPoint: EntryPoint?, input: [UInt64], outputCapacity: Int, version: UInt32 = abiVersion
    ) -> Result<[UInt64], Failure> {
        guard let entryPoint else { return .failure(.missingEntryPoint) }
        guard outputCapacity >= 0 else { return .failure(.invalidBuffer) }
        var output = [UInt64](repeating: 0, count: outputCapacity)
        var written: UInt = 0
        let status = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entryPoint(
                    version, inputBuffer.baseAddress, UInt(inputBuffer.count),
                    outputBuffer.baseAddress, UInt(outputBuffer.count), &written
                )
            }
        }
        guard status >= 0 else { return .failure(.invalidResponse) }
        guard status == 0 else { return .failure(Failure(rawValue: status) ?? .invalidResponse) }
        guard written <= UInt(outputCapacity) else { return .failure(.invalidResponse) }
        return .success(Array(output.prefix(Int(written))))
    }
}
