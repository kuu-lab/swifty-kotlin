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
    func repeatedNativeInitializationIsIdempotent() throws {
        // Resolve the C entry point itself, not the Swift bindings singleton.
        // The bundle is already initialized by featureSymbol; every explicit
        // call must return the same success status without reinitializing it.
        let initialize = try #require(LeanParser.featureSymbol(
            "kswiftk_lean_parser_init", as: LeanParser.Initialize.self
        ))
        for _ in 0 ..< 16 {
            #expect(initialize() == 1)
        }
        // The ordinary per-thread preparation and Lean result remain usable.
        #expect(try LeanParser.wasmBranchDepth(for: 7, in: [7]) == 0)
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
    func manualBridgeRejectsNullInputsAndOutputs() throws {
        // The public Swift wrappers always supply non-null output pointers.
        // Resolve the raw C ABI with optional pointers to exercise that boundary.
        typealias EmitSpan = @convention(c) (UnsafeRawPointer?, Int, Int) -> Void
        typealias ScanIdentifiers = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafeRawPointer?, EmitSpan?) -> UInt8
        typealias Cursor = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>?, UInt8, UInt64) -> UInt64
        typealias Window = @convention(c) (UnsafePointer<Int>?, Int, Int, Int, Int, UInt8,
                                          UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Int>?) -> Int32
        typealias Display = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>?) -> UnsafeMutablePointer<UInt8>?
        let scanIdentifiers = try #require(LeanParser.featureSymbol(
            "kswiftk_lean_parser_declaration_scan_identifiers", as: ScanIdentifiers.self
        ))
        let cursor = try #require(LeanParser.featureSymbol("kswiftk_lean_parser_scan_jvm_class_cursor", as: Cursor.self))
        let window = try #require(LeanParser.featureSymbol("kswiftk_lean_source_window", as: Window.self))
        let display = try #require(LeanParser.featureSymbol("kswiftk_lean_type_display", as: Display.self))

        // The generated borrowed scan reports success separately from its
        // synchronously emitted spans. Invalid calls must not emit anything.
        var emitted: [Range<Int>] = [17 ..< 18]
        let emit: EmitSpan = { state, start, stop in
            guard let state else { return }
            UnsafeMutableRawPointer(mutating: state)
                .assumingMemoryBound(to: [Range<Int>].self).pointee.append(start ..< stop)
        }
        withUnsafeMutablePointer(to: &emitted) { state in
            #expect(scanIdentifiers(nil, 1, state, emit) == 0)
            #expect(scanIdentifiers(nil, 0, nil, emit) == 0)
            #expect(scanIdentifiers(nil, 0, state, nil) == 0)
            #expect(state.pointee == [17 ..< 18])
            #expect(scanIdentifiers(nil, 0, state, emit) == 1)
            #expect(state.pointee == [17 ..< 18])
            let bytes = Array("x y".utf8)
            bytes.withUnsafeBufferPointer { input in
                #expect(scanIdentifiers(input.baseAddress, input.count, state, emit) == 1)
            }
            #expect(state.pointee == [17 ..< 18, 0 ..< 1, 2 ..< 3])
        }

        var output = 17

        var position = 0
        #expect(cursor(nil, 1, &position, 1, 0) == UInt64.max)
        #expect(cursor(nil, 0, nil, 1, 0) == UInt64.max)
        #expect(position == 0)
        // A zero-length NULL buffer remains a normal empty cursor, not a
        // malformed FFI argument: Lean's domain-level invalid cursor sentinel.
        #expect(cursor(nil, 0, &position, 1, 0) == UInt64(UInt32.max) + 1)
        #expect(cursor(nil, 0, &position, 0, 0) == 0)
        #expect(position == 0)

        var line = 11
        var start = 12
        var stop = 13
        #expect(window(nil, 1, 1, 0, 0, 0, &line, &start, &stop) == 0)
        #expect(window(nil, 0, 0, 0, 0, 0, nil, &start, &stop) == 0)
        #expect(window(nil, 0, 0, 0, 0, 0, &line, nil, &stop) == 0)
        #expect(window(nil, 0, 0, 0, 0, 0, &line, &start, nil) == 0)
        #expect(line == 11 && start == 12 && stop == 13)

        #expect(display(nil, 1, nil, 0, &output) == nil)
        #expect(display(nil, 0, nil, 1, &output) == nil)
        #expect(display(nil, 0, nil, 0, nil) == nil)
        #expect(output == 17)

        // A normal non-empty cursor still follows the real Lean computation.
        let bytes: [UInt8] = [0x12]
        let value = bytes.withUnsafeBufferPointer { cursor($0.baseAddress, $0.count, &position, 1, 0) }
        #expect(value == 0x12)
        #expect(position == 1)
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
        let read = try #require(LeanJVMRawAnnotation.scanJVMAnnotationValue(annotation[1..<4], skip: false))
        #expect(read.consumed == 3)
        #expect(read.entries.count == 1)
        let entry = try #require(read.entries.first)
        #expect(entry.kind == .constant)
        #expect(entry.first == 7)
        let skipped = try #require(LeanJVMRawAnnotation.scanJVMAnnotationValue(annotation[1..<4], skip: true))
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
    func manualCallbackBridgeRejectsNullRequiredArguments() throws {
        typealias AppendDependency = @convention(c) (UnsafeMutableRawPointer?, UInt32, UInt8) -> Void
        typealias ScanDependencies = @convention(c) (UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?, AppendDependency) -> Void
        typealias EmitSnapshot = @convention(c) (UnsafeMutableRawPointer?, UInt32) -> Void
        typealias Schedule = @convention(c) (UnsafePointer<UInt32>?, Int, UnsafeMutableRawPointer?,
                                            ScanDependencies?, EmitSnapshot?) -> UInt8
        typealias EmitAnnotation = @convention(c) (UnsafeMutableRawPointer?, UInt64) -> Void
        typealias ScanAnnotation = @convention(c) (UnsafePointer<UInt8>?, Int, UInt8,
                                                  UnsafeMutableRawPointer?, EmitAnnotation?) -> UInt
        typealias ReadConstant = @convention(c) (UnsafePointer<UInt8>?, Int, UInt8, UnsafeMutablePointer<UInt64>?) -> UInt8
        typealias EmitZip = @convention(c) (UnsafeMutableRawPointer?, UInt64, UInt64, UInt64, UInt64, UInt16, UInt32, UInt32) -> Void
        typealias DecodeZip = @convention(c) (UnsafePointer<UInt8>?, Int, UInt64, UInt64,
                                             UnsafeMutableRawPointer?, EmitZip?, UnsafeMutablePointer<UInt64>?) -> UInt64
        let schedule = try #require(LeanParser.featureSymbol("kswiftk_lean_parser_inline_snapshot_schedule", as: Schedule.self))
        let scanAnnotation = try #require(LeanParser.featureSymbol("kswiftk_lean_parser_jvm_annotation_value", as: ScanAnnotation.self))
        let readConstant = try #require(LeanParser.featureSymbol("kswiftk_lean_parser_jvm_annotation_constant", as: ReadConstant.self))
        let decodeZip = try #require(LeanParser.featureSymbol("kswiftk_lean_parser_decode_zip_directory", as: DecodeZip.self))

        let noDependencies: ScanDependencies = { _, _, _, _ in }
        let emitSnapshot: EmitSnapshot = { _, _ in }
        #expect(schedule(nil, 1, nil, noDependencies, emitSnapshot) == 0)
        #expect(schedule(nil, 0, nil, nil, emitSnapshot) == 0)
        #expect(schedule(nil, 0, nil, noDependencies, nil) == 0)
        // An opaque context is not itself a required output buffer.
        #expect(schedule(nil, 0, nil, noDependencies, emitSnapshot) == 1)
        let roots: [UInt32] = [7]
        let scheduled = roots.withUnsafeBufferPointer {
            schedule($0.baseAddress, $0.count, nil, noDependencies, emitSnapshot)
        }
        #expect(scheduled == 1)

        let emitAnnotation: EmitAnnotation = { opaque, word in
            opaque?.assumingMemoryBound(to: UInt64.self).pointee = word
        }
        let annotation: [UInt8] = [73, 0, 7]
        var entry: UInt64 = 99
        annotation.withUnsafeBufferPointer { bytes in
            withUnsafeMutablePointer(to: &entry) { output in
                let context = UnsafeMutableRawPointer(output)
                #expect(scanAnnotation(nil, 1, 0, context, emitAnnotation) == UInt.max)
                #expect(scanAnnotation(bytes.baseAddress, bytes.count, 0, context, nil) == UInt.max)
                #expect(scanAnnotation(bytes.baseAddress, bytes.count, 0, nil, emitAnnotation) == UInt.max)
                #expect(output.pointee == 99)
                #expect(scanAnnotation(nil, 0, 0, context, emitAnnotation) == 0)
                #expect(output.pointee == 99)
                #expect(scanAnnotation(bytes.baseAddress, bytes.count, 0, context, emitAnnotation) == 3)
                #expect(output.pointee == (1 | (7 << 8)))
            }
        }

        var bits: UInt64 = 99
        let constant: [UInt8] = [1, 2, 3, 4]
        constant.withUnsafeBufferPointer { bytes in
            #expect(readConstant(nil, 4, 0, &bits) == 0)
            #expect(readConstant(bytes.baseAddress, bytes.count, 0, nil) == 0)
            #expect(bits == 99)
            #expect(readConstant(bytes.baseAddress, bytes.count, 0, &bits) == 1)
            #expect(bits == 0x01020304)
        }

        let emitZip: EmitZip = { _, _, _, _, _, _, _, _ in Issue.record("Unexpected ZIP entry") }
        var errorName: [UInt64] = [11, 12]
        // Empty EOCD: valid ZIP with no records.
        let archive: [UInt8] = [0x50, 0x4b, 0x05, 0x06] + Array(repeating: 0, count: 18)
        errorName.withUnsafeMutableBufferPointer { error in
            #expect(decodeZip(nil, 1, 100, 100, nil, emitZip, error.baseAddress) == UInt64.max)
            #expect(decodeZip(nil, 0, 100, 100, nil, nil, error.baseAddress) == UInt64.max)
            #expect(decodeZip(nil, 0, 100, 100, nil, emitZip, nil) == UInt64.max)
            #expect(error[0] == 11 && error[1] == 12)
            #expect(decodeZip(nil, 0, 100, 100, nil, emitZip, error.baseAddress) == 1)
            let decoded = archive.withUnsafeBufferPointer {
                decodeZip($0.baseAddress, $0.count, 100, 100, nil, emitZip, error.baseAddress)
            }
            #expect(decoded == 0)
            #expect(error[0] == 11 && error[1] == 12)
        }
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
    func methodDescriptorRejectsNullNonemptyOutputBuffer() throws {
        typealias MethodDescriptor = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>?) -> Int
        let descriptor = try #require(LeanParser.featureSymbol(
            "kswiftk_lean_parser_method_descriptor", as: MethodDescriptor.self
        ))
        // The output buffer has one slot per input byte; an empty input has
        // zero output capacity, so its nil base address remains valid.
        #expect(descriptor(nil, 0, nil) == 0)

        let bytes = Array("(I)V".utf8)
        var ends = [Int](repeating: -1, count: bytes.count)
        bytes.withUnsafeBufferPointer { input in
            #expect(descriptor(input.baseAddress, input.count, nil) == -1)
            let count = ends.withUnsafeMutableBufferPointer { output in
                descriptor(input.baseAddress, input.count, output.baseAddress)
            }
            #expect(count == 2)
        }
        #expect(ends == [2, 4, -1, -1])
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

#if canImport(Testing)
// Exercise the production Lean boundary without loading bundled Kotlin declarations.
// The full source/metadata integration regressions stay in the nightly sema scope.
@Suite
struct LeanFFIStdlibIndependentTests {
    @Test
    func foldAccumulatorRetriesOnlyClosedExpectedNominalTypes() throws {
        let cases: [([UInt8], UInt64, Bool, Bool)] = [
            ([1, 2, 1, 0], 2, false, true),
            ([1, 0, 1, 0], 2, false, false),
            ([1, 2, 1, 2], 2, false, false),
            ([1, 2, 1, 0], 2, true, false),
            ([0, 2, 1, 0], 2, false, false),
            ([1, 2, 0, 0], 2, false, false),
        ]
        for (kinds, start, hasParameter, expected) in cases {
            let result = try #require(LeanParser.runScan(FoldAccumulatorInput(
                kinds: kinds, expectedStart: start, expectedHasTypeParameter: hasParameter
            )))
            #expect(result.retryWithExpected == expected)
        }

        let inputs = [
            FoldContextualInitialInput(hasError: false, isSubtype: true),
            FoldContextualInitialInput(hasError: true, isSubtype: true),
            FoldContextualInitialInput(hasError: false, isSubtype: false),
            FoldContextualInitialInput(hasError: true, isSubtype: false),
        ]
        let results = try #require(LeanParser.runWordBatch(inputs))
        #expect(results.map(\.acceptContextual) == [true, false, false, false])
    }

    @Test
    func generatedMemberTransformKeepsCandidateOrderAndInvalidOperationSentinel() throws {
        let sequence = LeanMemberTransformInference.flatMapCandidates(
            expectedUseful: true, expectedSequence: true, iterableAvailable: true, sequenceAvailable: true
        )
        let iterable = LeanMemberTransformInference.flatMapCandidates(
            expectedUseful: true, expectedSequence: false, iterableAvailable: true, sequenceAvailable: true
        )
        let fallback = LeanMemberTransformInference.flatMapCandidates(
            expectedUseful: false, expectedSequence: true, iterableAvailable: true, sequenceAvailable: true
        )
        #expect(sequence == [.flatMapSequenceNonNull, .flatMapIterableNonNull, .flatMapAny])
        #expect(iterable == [.flatMapIterableNonNull, .flatMapSequenceNonNull, .flatMapAny])
        #expect(fallback == [.flatMapAny])
        let invalid = LeanParser.memberTransformInference(
            operation: 255, expectedUseful: 1, expectedSequence: 1, iterableAvailable: 1,
            sequenceAvailable: 1, isFallback: 0, emittedError: 0
        )
        #expect(invalid == .max)
        let scalar = try #require(MemberTransformInferencePlanScalar(resolve: LeanParser.resolveFeatureSymbol))
        let wireResult = scalar.call(MemberTransformInferencePlanInput(
            operation: 255, expectedUseful: 1, expectedSequence: 1, iterableAvailable: 1,
            sequenceAvailable: 1, isFallback: 0, emittedError: 0
        ))
        #expect(wireResult?.packedPlan == UInt32.max)
        #expect(MemberTransformInferencePlanScalar(resolve: { _ in nil }) == nil)
    }

    @Test
    func firstNotNullTransformUsesExpectedCandidateBeforeFallback() {
        #expect(LeanMemberTransformInference.firstNotNullCandidates(expectedUseful: true)
            == [.firstNotNullNullableExpected, .firstNotNullFallback])
        #expect(LeanMemberTransformInference.firstNotNullCandidates(expectedUseful: false)
            == [.firstNotNullFallback])
        #expect(LeanMemberTransformInference.attemptAction(emittedError: false, isFallback: false) == .accept)
        #expect(LeanMemberTransformInference.attemptAction(emittedError: true, isFallback: false) == .rollback)
        #expect(LeanMemberTransformInference.attemptAction(emittedError: true, isFallback: true) == .accept)
    }

    @Test
    func callsInPlacePromotionUsesGuaranteedInvocationsAndRejectsSafeCalls() throws {
        let exact = SymbolID(rawValue: 1)
        let atLeast = SymbolID(rawValue: 2)
        let atMost = SymbolID(rawValue: 3)
        let unknown = SymbolID(rawValue: 4)
        let first = SymbolID(rawValue: 11)
        let second = SymbolID(rawValue: 12)
        let rejected = SymbolID(rawValue: 13)
        let effects = [
            ContractCallsInPlaceEffect(parameterSymbol: exact, kind: .exactlyOnce),
            ContractCallsInPlaceEffect(parameterSymbol: atLeast, kind: .atLeastOnce),
            ContractCallsInPlaceEffect(parameterSymbol: atMost, kind: .atMostOnce),
            ContractCallsInPlaceEffect(parameterSymbol: unknown, kind: .unknown),
        ]
        let parameters = [exact, atLeast, atMost, unknown]
        let mapping = [0: 1, 1: 0, 2: 2, 3: 3]
        let initialized = [[first, second], [first], [rejected], [rejected]]
        let promoted = LeanParser.callsInPlacePromotionCandidates(
            isSafeCall: false, parameterSymbols: parameters, parameterMapping: mapping,
            effects: effects, initializedByArgument: initialized
        )
        #expect(Set(promoted) == [first, second])
        #expect(promoted.count == 2)
        #expect(LeanParser.callsInPlacePromotionCandidates(
            isSafeCall: true, parameterSymbols: parameters, parameterMapping: mapping,
            effects: effects, initializedByArgument: initialized
        ).isEmpty)

        let evidence: [(Bool, Bool, Bool, Bool, Bool)] = [
            (false, true, true, true, false),
            (true, false, false, true, true),
            (true, true, true, false, true),
            (true, true, false, false, false),
            (true, false, true, false, false),
        ]
        for (parameter, inline, nonLocal, contract, expected) in evidence {
            let result = try #require(LeanParser.bindings?.scalars.inPlaceParameter.call(InPlaceParameterInput(
                hasParameter: parameter, isInline: inline, allowsNonLocalReturn: nonLocal,
                hasCallsInPlaceEffect: contract
            )))
            #expect(result.isInPlace == expected)
        }
    }

    @Test
    func arrayConstructorDispatchPreservesShadowingAndAliasTargets() throws {
        let planner = LeanArrayConstructorTargetPlanner.self
        guard case .noMatch = planner.select(
            calleeName: "IntArray", scopeFirstNamespaces: ["local"], visibleDeclarationKinds: [0]
        ) else { Issue.record("Local array declaration should shadow builtin"); return }
        guard case .noMatch = planner.select(
            calleeName: "Values", scopeFirstNamespaces: ["local", "local"], visibleDeclarationKinds: [3, 1]
        ) else { Issue.record("Visible function must block array alias interception"); return }
        guard case .builtin(.intArray) = planner.select(
            calleeName: "IntArray", scopeFirstNamespaces: ["kotlin"], visibleDeclarationKinds: [2]
        ) else { Issue.record("Expected the builtin primitive array"); return }
        guard case .aliases(let indices) = planner.select(
            calleeName: "Values", scopeFirstNamespaces: ["local", "local"], visibleDeclarationKinds: [0, 3]
        ) else { Issue.record("Expected visible alias selection"); return }
        #expect(indices == [1])
        let generic = try #require(planner.planAlias(
            isClassType: true, isNonNull: true, fqName: ["kotlin", "Array"], symbolName: "Array",
            firstArgument: .value(typeParameterSymbol: nil), typeParameterSymbols: []
        ))
        #expect(generic.arrayKind == .array)
        guard case .expanded = generic.elementType else { Issue.record("Expected expanded generic type"); return }
        let primitive = try #require(planner.planAlias(
            isClassType: true, isNonNull: true, fqName: ["kotlin", "IntArray"], symbolName: "IntArray",
            firstArgument: .none, typeParameterSymbols: []
        ))
        #expect(primitive.arrayKind == .intArray)
        guard case .none = primitive.elementType else { Issue.record("Primitive array has no element argument"); return }
    }

    @Test
    func comparisonDispatchRetainsEveryPrimitiveFixedArityKind() {
        typealias Op = LeanBindings.StdlibComparisonCall.Operation
        typealias Numeric = LeanBindings.StdlibComparisonCall.NumericType
        typealias Kind = LeanBindings.StdlibComparisonCall.Kind
        let cases: [(Op, Numeric, Kind, Kind)] = [
            (.maxOf, .int, .maxOfInt, .maxOfInt3),
            (.maxOf, .long, .maxOfLong, .maxOfLong3),
            (.maxOf, .double, .maxOfDouble, .maxOfDouble3),
            (.maxOf, .float, .maxOfFloat, .maxOfFloat3),
            (.minOf, .int, .minOfInt, .minOfInt3),
            (.minOf, .long, .minOfLong, .minOfLong3),
            (.minOf, .double, .minOfDouble, .minOfDouble3),
            (.minOf, .float, .minOfFloat, .minOfFloat3),
            (.minOf, .byte, .minOfByte, .minOfByte3),
            (.minOf, .short, .minOfShort, .minOfShort3),
        ]
        for (operation, numeric, binary, ternary) in cases {
            for (arity, expected) in [(UInt64(2), binary), (UInt64(3), ternary)] {
                #expect(LeanParser.classifyStdlibComparisonCall(StdlibComparisonCallInput(
                    shadowed: false, hasStdlibCandidate: true, hasOtherTopLevelCandidate: false,
                    operation: operation, numericType: numeric, arity: arity
                )) == expected)
            }
        }
        for (shadowed, hasStdlib, other, arity) in [
            (true, true, false, UInt64(2)), (false, false, false, UInt64(2)),
            (false, true, true, UInt64(2)), (false, true, false, UInt64(1))
        ] {
            #expect(LeanParser.classifyStdlibComparisonCall(StdlibComparisonCallInput(
                shadowed: shadowed, hasStdlibCandidate: hasStdlib, hasOtherTopLevelCandidate: other,
                operation: .maxOf, numericType: .int, arity: arity
            )) == nil)
        }
    }

    @Test
    func contractImplicationsPreserveReturnConditionMappingAndReceiver() throws {
        let first = ExprID(rawValue: 1)
        let second = ExprID(rawValue: 2)
        let receiver = ExprID(rawValue: 3)
        let targetType = TypeID(rawValue: 4)
        let effects = [
            ContractImplicationEffect(parameterIndex: 0, returnCondition: .returnsTrue, argumentCondition: .nonNull),
            ContractImplicationEffect(parameterIndex: 1, returnCondition: .returnsFalse, argumentCondition: .booleanFalse),
            ContractImplicationEffect(target: .extensionReceiver, returnCondition: .returnsNotNull,
                                      argumentCondition: .isType, targetType: targetType),
            ContractImplicationEffect(parameterIndex: 0, returnCondition: .normally, argumentCondition: .booleanTrue),
        ]
        let arguments = [CallArgument(expr: first), CallArgument(expr: second)]
        let onTrue = try #require(LeanParser.contractImplicationPlan(
            effects: effects, result: .returnsTrue, arguments: arguments,
            parameterMapping: [0: 1, 1: 0], receiver: receiver, hasReceiverType: true
        ))
        #expect(onTrue.map { $0.argument } == [second, receiver, second])
        if onTrue.count == 3 {
            guard case .nonNull = onTrue[0].narrowing,
                  case .isType(let actual) = onTrue[1].narrowing,
                  case .booleanTrue = onTrue[2].narrowing
            else { Issue.record("Unexpected contract narrowing order"); return }
            #expect(actual == targetType)
        }
        let onFalse = try #require(LeanParser.contractImplicationPlan(
            effects: effects, result: .returnsFalse, arguments: arguments,
            parameterMapping: [0: 1, 1: 0], receiver: nil, hasReceiverType: true
        ))
        #expect(onFalse.map { $0.argument } == [first, second])
        if onFalse.count == 2 {
            guard case .booleanFalse = onFalse[0].narrowing,
                  case .booleanTrue = onFalse[1].narrowing
            else { Issue.record("Expected false and normal-return narrowings"); return }
        }
        let onNull = try #require(LeanParser.contractImplicationPlan(
            effects: effects, result: .returnsNull, arguments: arguments,
            parameterMapping: [0: 1, 1: 0], receiver: receiver, hasReceiverType: true
        ))
        #expect(onNull.map { $0.argument } == [second])
        if let operation = onNull.first {
            guard case .booleanTrue = operation.narrowing else {
                Issue.record("Only normal-return narrowing should apply"); return
            }
        }
    }
}
#endif
