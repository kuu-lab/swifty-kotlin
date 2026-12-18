@testable import CompilerCore
import Testing

@Suite
struct LeanBatchCallTests {
    private static let copyInput: LeanBatchCall.EntryPoint = { version, input, count, output, capacity, written in
        guard version == LeanBatchCall.abiVersion else { return LeanBatchCall.Failure.unsupportedVersion.rawValue }
        guard count <= capacity else { return LeanBatchCall.Failure.outputTooSmall.rawValue }
        for index in 0 ..< Int(count) {
            guard let input, let output else { return LeanBatchCall.Failure.invalidBuffer.rawValue }
            output[index] = input[index]
        }
        written.pointee = count
        return 0
    }

    @Test
    func returnsZeroPrefixAndFullWrites() throws {
        #expect(try LeanBatchCall.invoke(Self.copyInput, input: [], outputCapacity: 0).get() == [])
        #expect(try LeanBatchCall.invoke(Self.copyInput, input: [], outputCapacity: 8).get() == [])
        let input: [UInt64] = [42, 0, .max]
        for capacity in [input.count, input.count + 16] {
            var result = try LeanBatchCall.invoke(Self.copyInput, input: input, outputCapacity: capacity).get()
            #expect(result == input)
            let alias = result
            result[0] = 7
            #expect(alias == input)
        }
    }

    private static let overreport: LeanBatchCall.EntryPoint = { _, _, _, _, capacity, written in
        written.pointee = capacity + 1
        return 0
    }

    private static let invalidStatus: LeanBatchCall.EntryPoint = { _, _, _, _, _, _ in -42 }

    @Test
    func rejectsInvalidWrittenCountsAndStatuses() {
        #expect(LeanBatchCall.invoke(Self.overreport, input: [], outputCapacity: 2) == .failure(.invalidResponse))
        #expect(LeanBatchCall.invoke(Self.invalidStatus, input: [], outputCapacity: 2) == .failure(.invalidResponse))
        #expect(LeanBatchCall.invoke(Self.copyInput, input: [1], outputCapacity: 0) == .failure(.outputTooSmall))
        #expect(LeanBatchCall.invoke(Self.copyInput, input: [], outputCapacity: 1, version: 0) == .failure(.unsupportedVersion))
        #expect(LeanBatchCall.invoke(Self.copyInput, input: [], outputCapacity: -1) == .failure(.invalidBuffer))
        #expect(LeanBatchCall.invoke(nil, input: [], outputCapacity: 0) == .failure(.missingEntryPoint))
    }
}
