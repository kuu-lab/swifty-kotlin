@testable import CompilerCore
import Testing

/// Representative Lean/C/Swift transport smoke tests only. Operation-specific
/// behavior, source integration and custom adapter invariants remain in their
/// original domain suites under the nightly Lean check scope.
@Suite
struct LeanFFITests {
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

    private static let overreport: LeanBatchCall.EntryPoint = { _, _, _, _, capacity, written in
        written.pointee = capacity + 1
        return 0
    }

    private static let invalidStatus: LeanBatchCall.EntryPoint = { _, _, _, _, _, _ in -42 }

    private struct RejectedRequest: LeanWordRequest {
        // No generated typed operation has a dispatch key of zero.
        static let key: UInt64 = 0
        static let inputWidth = 1
        static let outputWidth = 1

        func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
            words[start] = 0
        }

        static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> UInt64? {
            words[start]
        }
    }

    private struct OverflowingRequest: LeanWordRequest {
        static let key: UInt64 = 0
        static let inputWidth = Int.max
        static let outputWidth = 1

        func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
            Issue.record("An overflowing request must not be encoded")
        }

        static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> UInt64? {
            Issue.record("An overflowing request must not be decoded")
            return nil
        }
    }

    @Test
    func scalarPrimitiveTransport() {
        #expect(LeanJVMNumericConversion.narrowingOpcode(for: .byte) == 0x91)
        #expect(LeanJVMNumericConversion.narrowingOpcode(for: .int) == 0)
        #expect(LeanParser.allowsJVMTailrecDefaults(JVMTailrecDefaultsInput(
            hasOmittedArguments: false, hasBinding: false, ownerMatches: false
        )))
        #expect(!LeanParser.allowsJVMTailrecDefaults(JVMTailrecDefaultsInput(
            hasOmittedArguments: true, hasBinding: true, ownerMatches: false
        )))
    }

    @Test
    func ownedUTF8RoundTripsAcrossLegacyCResults() throws {
        // These legacy wrappers copy returned malloc storage and defer free.
        // Check preservation after subsequent calls, not allocation/leak counts.
        let empty = try #require(LeanParser.quoteDiagnosticJSON(""))
        let text = "日本語😀"
        let quoted = try #require(LeanParser.quoteDiagnosticJSON(text))
        #expect(empty == "\"\"")
        #expect(quoted == "\"日本語😀\"")
        for original in ["", text] {
            let encoded = LeanParser.encodeMetadataConst(.string, word: 0, text: original)
            let decoded = try #require(LeanParser.decodeMetadataConst(encoded))
            #expect(decoded.tag == .string)
            #expect(decoded.text.utf8.elementsEqual(original.utf8))
        }
        #expect(empty == "\"\"")
        #expect(quoted == "\"日本語😀\"")
    }

    @Test
    func callerOwnedVariableCollectionsAndByteInputs() throws {
        // The generated dispatcher uses caller-owned buffers; returned arrays
        // must survive future calls and mutation of another Swift value.
        let empty = try #require(LeanParser.runScan(BlockNormalizationInput(words: [])))
        #expect(empty.valid == 1)
        #expect(empty.entries == [0])
        let values: [UInt64] = [99, 0, 4, 1, 2, 99]
        let result = try #require(LeanParser.runScan(BlockNormalizationInput(words: Array(values[1..<5]))))
        #expect(result.valid == 1)
        #expect(result.entries == [2, 4])
        var copy = result.entries
        copy[0] = 0
        #expect(result.entries == [2, 4])
        #expect(copy == [0, 4])
        let next = try #require(LeanParser.runScan(BlockNormalizationInput(words: [])))
        #expect(next.entries == [0])
        #expect(result.entries == [2, 4])

        // Actual borrowed ArraySlice callback ABI: offset excludes outer bytes.
        // A valid JVM integer annotation value: tag 'I', constant pool index 7.
        let annotation: [UInt8] = [99, 73, 0, 7, 99]
        let read = try #require(LeanParser.scanJVMAnnotationValue(annotation[1..<4], skip: false))
        #expect(read.consumed == 3)
        #expect(read.entries.count == 1)
        let entry = try #require(read.entries.first)
        #expect(entry.kind == .constant)
        #expect(entry.first == 7)
        let skipped = try #require(LeanParser.scanJVMAnnotationValue(annotation[1..<4], skip: true))
        #expect(skipped.consumed == 3)
        #expect(skipped.entries.isEmpty)
        #expect(entry.first == 7)

        let zero = try #require(LeanParser.runScan(StdlibSnapshotFingerprintInput(bytes: [])))
        #expect(zero.secondLane == 0x9e3779b97f4a7c15)
        // UTF-8 bytes of an ordinary multibyte String, fixed reference value.
        let bytes = Array("日本語😀".utf8)
        let multi = try #require(LeanParser.runScan(StdlibSnapshotFingerprintInput(bytes: bytes)))
        #expect(multi.secondLane == 0x800dd956506ca1ad)
    }

    @Test
    func fixedRecordFieldsKeepOrderAndWidths() throws {
        let rows = [
            KlibBinaryEncodingInput(code: 0, usesZigZag: 0),
            KlibBinaryEncodingInput(code: 1, usesZigZag: 0),
        ]
        let result = try #require(LeanParser.runWordBatch(rows))
        #expect(result.count == 2)
        guard result.count == 2 else { return }
        #expect(result[0].first == 0)
        #expect(result[0].second == 0)
        #expect(result[0].start == 0)
        #expect(result[0].finish == 0)
        #expect(result[0].projectionIsStar == 1)
        #expect(result[0].projectionOrdinal == 2)
        #expect(result[0].projectionTypeIndex == 0)
        #expect(result[1].first == 1)
        #expect(result[1].second == 0)
        #expect(result[1].start == 1)
        #expect(result[1].finish == 1)
        #expect(result[1].projectionIsStar == 0)
        #expect(result[1].projectionOrdinal == 0)
        #expect(result[1].projectionTypeIndex == 0)
    }

    @Test
    func optionalResultsDistinguishPresentFromAbsent() throws {
        #expect(LeanParser.classifyStdlibComparisonCall(StdlibComparisonCallInput(
            shadowed: false, hasStdlibCandidate: true, hasOtherTopLevelCandidate: false,
            operation: .maxOf, numericType: .int, arity: 2
        )) == .maxOfInt)
        #expect(LeanParser.classifyStdlibComparisonCall(StdlibComparisonCallInput(
            shadowed: false, hasStdlibCandidate: false, hasOtherTopLevelCandidate: false,
            operation: .maxOf, numericType: .int, arity: 2
        )) == nil)
        // Zero is a valid branch depth, not the absent result.
        #expect(try LeanParser.wasmBranchDepth(for: 7, in: [7]) == 0)
        #expect(try LeanParser.wasmBranchDepth(for: 8, in: [7]) == nil)
    }

    @Test
    func batchSuccessAndOwnership() throws {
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
        // Original WordBatchTransportTests parameter matrix: 51 rows fit
        // the temporary buffer; 52 cross the 2 KiB stack/heap threshold.
        for count in [1, 51, 52, 80] {
            let inputs = (0 ..< count).map { index in
                ClosureCapturePlanInput(captureCount: UInt64(index + 1), captureIndex: UInt64(index))
            }
            let results = try #require(LeanParser.runWordBatch(inputs))
            #expect(results.count == count)
            for (index, result) in results.enumerated() {
                #expect(result.valid)
                #expect(result.slotCount == UInt64(index + 3))
                #expect(result.fieldOffset == UInt64(index + 2))
            }
        }
    }

    @Test
    func batchRejectsUnavailableAndInvalidStatus() {
        #expect(LeanBatchCall.invoke(Self.overreport, input: [], outputCapacity: 2) == .failure(.invalidResponse))
        #expect(LeanBatchCall.invoke(Self.invalidStatus, input: [], outputCapacity: 2) == .failure(.invalidResponse))
        #expect(LeanBatchCall.invoke(Self.copyInput, input: [1], outputCapacity: 0) == .failure(.outputTooSmall))
        #expect(LeanBatchCall.invoke(Self.copyInput, input: [], outputCapacity: 1, version: 0) == .failure(.unsupportedVersion))
        #expect(LeanBatchCall.invoke(Self.copyInput, input: [], outputCapacity: -1) == .failure(.invalidBuffer))
        #expect(LeanBatchCall.invoke(nil, input: [], outputCapacity: 0) == .failure(.missingEntryPoint))
        #expect(LeanParser.runWordBatch([] as [ClosureCapturePlanInput]) == nil)
        #expect(LeanParser.runWordBatch([RejectedRequest()]) == nil)
        #expect(LeanParser.runWordBatch(Array(repeating: RejectedRequest(), count: 128)) == nil)
        #expect(LeanParser.runWordBatch([OverflowingRequest()]) == nil)
        #expect(LeanParser.runWordBatch([OverflowingRequest(), OverflowingRequest()]) == nil)
    }
}
