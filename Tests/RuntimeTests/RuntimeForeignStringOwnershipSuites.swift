#if canImport(Testing)
@testable import Runtime
import Testing
import Foundation
import RuntimeABI

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeProcessStreamCacheTests {
    @Test
    func processWithoutPipesSharesNullInputButNotOutput() throws {
        let first = RuntimeProcessBox(process: Process(), pid: 0, stdinPipe: nil, stdoutPipe: nil, stderrPipe: nil)
        let second = RuntimeProcessBox(process: Process(), pid: 0, stdinPipe: nil, stdoutPipe: nil, stderrPipe: nil)

        let error = first.errorStreamRaw()
        let input = first.inputStreamRaw()
        let output = first.outputStreamRaw()
        try #require(input != 0 && output != 0)
        #expect(error == input)
        #expect(output != input)
        #expect(first.errorStreamRaw() == error)
        #expect(first.inputStreamRaw() == input)
        #expect(first.outputStreamRaw() == output)
        #expect(second.inputStreamRaw() == second.errorStreamRaw())
        #expect(second.inputStreamRaw() != input)
        #expect(second.outputStreamRaw() != output)
        #expect(second.outputStreamRaw() == second.outputStreamRaw())
        var thrown = 123
        #expect(__kk_input_stream_read(input, &thrown) == -1)
        #expect(thrown == 0)
        let bytes = runtimeTestMakeArray([65])
        #expect(__kk_output_stream_write_range(output, bytes, 0, 0, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_output_stream_write_range(output, bytes, 0, 1, &thrown) == 0)
        #expect(throwableBox(from: thrown)?.message == "Stream closed")
    }

    @Test
    func processPipeAndNullStreamCachesRemainDistinct() throws {
        let stdout = Pipe()
        let stderr = Pipe()
        defer {
            try? stdout.fileHandleForReading.close()
            try? stdout.fileHandleForWriting.close()
            try? stderr.fileHandleForReading.close()
            try? stderr.fileHandleForWriting.close()
        }
        let process = RuntimeProcessBox(process: Process(), pid: 0, stdinPipe: nil, stdoutPipe: stdout, stderrPipe: stderr)
        try stdout.fileHandleForWriting.write(contentsOf: Data([65]))
        try stderr.fileHandleForWriting.write(contentsOf: Data([66]))
        try stdout.fileHandleForWriting.close()
        try stderr.fileHandleForWriting.close()

        let input = process.inputStreamRaw()
        let error = process.errorStreamRaw()
        let output = process.outputStreamRaw()
        try #require(Set([input, error, output]).count == 3)
        #expect(process.inputStreamRaw() == input)
        #expect(process.errorStreamRaw() == error)
        #expect(process.outputStreamRaw() == output)
        var thrown = 123
        #expect(__kk_input_stream_read(input, &thrown) == 65)
        #expect(thrown == 0)
        #expect(__kk_input_stream_read(error, &thrown) == 66)
        #expect(thrown == 0)
        #expect(__kk_input_stream_read(input, &thrown) == -1)
        #expect(thrown == 0)
        #expect(__kk_input_stream_read(error, &thrown) == -1)
        #expect(thrown == 0)

        let onePipe = Pipe()
        defer {
            try? onePipe.fileHandleForReading.close()
            try? onePipe.fileHandleForWriting.close()
        }
        let mixed = RuntimeProcessBox(process: Process(), pid: 0, stdinPipe: nil, stdoutPipe: onePipe, stderrPipe: nil)
        let nullError = mixed.errorStreamRaw()
        let pipeInput = mixed.inputStreamRaw()
        try #require(nullError != pipeInput)
        #expect(mixed.errorStreamRaw() == nullError)
        #expect(mixed.inputStreamRaw() == pipeInput)
        #expect(__kk_input_stream_read(nullError, &thrown) == -1)
        #expect(thrown == 0)
    }
}

/// KUU-815: flat String buffers used to be pinned forever by a strong
/// process-global registry with no release path. Storages are now managed
/// runtime objects (`objectPointers` + `kk_flat_string_release`), the index
/// only weakly references them, and the raw↔flat bridges deduplicate instead
/// of accumulating a fresh buffer/box per call.
@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeFlatStringOwnershipTests {
    private func toFlat(
        _ raw: Int
    ) -> (data: UnsafeMutablePointer<UInt8>?, length: Int, byteCount: Int, hash: Int) {
        var length = 0
        var byteCount = 0
        var hash = 0
        let data = kk_string_to_flat(raw, &length, &byteCount, &hash)
        return (data, length, byteCount, hash)
    }

    private func registerFlat(
        _ value: String
    ) -> (data: UnsafePointer<UInt8>?, length: Int, byteCount: Int, hash: Int) {
        var length = 0
        var byteCount = 0
        var hash = 0
        let data = runtimeRegisterFlatString(
            value,
            outLength: &length,
            outByteCount: &byteCount,
            outHash: &hash
        )
        return (data.map { UnsafePointer($0) }, length, byteCount, hash)
    }

    @Test func toFlatReusesOneBufferPerStringBox() {
        let raw = runtimeMakeStringRaw("kuu-815-to-flat")
        let before = runtimeFlatStringLiveStorageCountForTesting()

        let first = toFlat(raw)
        let second = toFlat(raw)

        #expect(first.data != nil)
        #expect(first.data == second.data)
        #expect(first.length == second.length)
        #expect(first.byteCount == second.byteCount)
        #expect(runtimeFlatStringLiveStorageCountForTesting() == before + 1)
    }

    @Test func fromFlatDeduplicatesToCanonicalBox() {
        let flat = registerFlat("kuu-815-from-flat")

        let firstRaw = kk_string_from_flat(flat.data, flat.length, flat.byteCount, flat.hash)
        let secondRaw = kk_string_from_flat(flat.data, flat.length, flat.byteCount, flat.hash)

        #expect(firstRaw != 0)
        #expect(firstRaw == secondRaw)
        #expect(runtimeStringFromRaw(firstRaw) == "kuu-815-from-flat")
    }

    @Test func flatRawRoundTripResolvesToOriginBox() {
        let raw = runtimeMakeStringRaw("kuu-815-round-trip")
        let flat = toFlat(raw)

        let bridgedRaw = kk_string_from_flat(
            flat.data.map { UnsafePointer($0) },
            flat.length,
            flat.byteCount,
            flat.hash
        )

        #expect(bridgedRaw == raw)
    }

    /// KUU-3614: a null `String?` flattens to a nil data pointer, and boxing
    /// it must yield the raw-boundary null sentinel rather than a bare 0 —
    /// `runtimeValuesEqual`/`kk_structural_eq` (and every `== null`/Elvis/`?.`
    /// check) recognize only `runtimeNullSentinelInt` as null in erased slots.
    @Test func fromFlatNilDataReturnsNullSentinel() {
        let raw = kk_string_from_flat(nil, 0, 0, 0)

        #expect(raw == runtimeNullSentinelInt)

        var length = -1
        var byteCount = -1
        var hash = -1
        let flatData = kk_string_to_flat(raw, &length, &byteCount, &hash)
        #expect(flatData == nil)
        #expect(length == 0)
        #expect(byteCount == 0)
        #expect(hash == 0)
    }

    @Test func flatBridgeDistinguishesEmptyAndNullAndAllowsOmittedOutputs() {
        let raw = runtimeMakeStringRaw("")
        let empty = toFlat(raw)
        #expect(empty.data != nil)
        #expect(empty.length == 0)
        #expect(empty.byteCount == 0)
        #expect(empty.hash == 0)
        #expect(kk_string_to_flat(raw, nil, nil, nil) == empty.data)
        let bridgedRaw = kk_string_from_flat(empty.data.map { UnsafePointer($0) }, 0, 0, 0)
        #expect(bridgedRaw == raw)

        for nullRaw in [0, runtimeNullSentinelInt] {
            var length = -1
            var byteCount = -1
            var hash = -1
            #expect(kk_string_to_flat(nullRaw, &length, &byteCount, &hash) == nil)
            #expect(length == 0)
            #expect(byteCount == 0)
            #expect(hash == 0)
            #expect(kk_string_to_flat(nullRaw, nil, nil, nil) == nil)
        }
    }

    @Test func flatStringReleaseFreesAndIsIdempotent() {
        let flat = registerFlat("kuu-815-release")
        let before = runtimeFlatStringLiveStorageCountForTesting()

        #expect(kk_flat_string_release(flat.data) == 1)
        #expect(runtimeFlatStringLiveStorageCountForTesting() == before - 1)
        #expect(runtimeFlatStringRegisteredUTF16CodeUnits(data: flat.data) == nil)

        // Stale pointers after release are safe no-ops.
        #expect(kk_flat_string_release(flat.data) == 0)
        #expect(kk_flat_string_release(nil) == 0)
    }

    @Test func releaseOnLiteralBufferIsANoOp() {
        // A foreign pointer (not produced by the flat registry) must never be
        // released: literals are static memory the runtime does not own.
        let literalBytes = Array("literal".utf8)
        let released = literalBytes.withUnsafeBufferPointer { buffer in
            kk_flat_string_release(buffer.baseAddress)
        }
        #expect(released == 0)
    }

    @Test func releasedFlatBufferIsRecreatedOnNextBridge() {
        let raw = runtimeMakeStringRaw("kuu-815-recreate")
        let first = toFlat(raw)
        #expect(kk_flat_string_release(first.data.map { UnsafePointer($0) }) == 1)

        let second = toFlat(raw)

        #expect(second.data != nil)
        #expect(second.length == first.length)
        #expect(second.byteCount == first.byteCount)
        #expect(runtimeStringFromFlatFields(
            data: second.data.map { UnsafePointer($0) },
            length: second.length,
            byteCount: second.byteCount,
            hash: second.hash
        ) == "kuu-815-recreate")
    }

    @Test func registerFlatStringResultSharesBoxStorage() {
        let raw = runtimeMakeStringRaw("kuu-815-result")

        var firstLength = 0
        var firstByteCount = 0
        var firstHash = 0
        let firstData = runtimeRegisterFlatStringResult(
            raw,
            outLength: &firstLength,
            outByteCount: &firstByteCount,
            outHash: &firstHash
        )

        var secondLength = 0
        var secondByteCount = 0
        var secondHash = 0
        let secondData = runtimeRegisterFlatStringResult(
            raw,
            outLength: &secondLength,
            outByteCount: &secondByteCount,
            outHash: &secondHash
        )

        #expect(firstData != nil)
        #expect(firstData == secondData)
        #expect(firstByteCount == secondByteCount)
    }

    @Test func releasedStorageStillResolvesItsCanonicalBox() {
        // The canonical box is an independent managed handle: releasing the
        // flat buffer does not invalidate a raw obtained earlier.
        let raw = runtimeMakeStringRaw("kuu-815-canonical-after-release")
        let flat = toFlat(raw)
        let bridgedRaw = kk_string_from_flat(
            flat.data.map { UnsafePointer($0) },
            flat.length,
            flat.byteCount,
            flat.hash
        )

        #expect(kk_flat_string_release(flat.data.map { UnsafePointer($0) }) == 1)
        #expect(runtimeStringFromRaw(bridgedRaw) == "kuu-815-canonical-after-release")
    }
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeProcessArgumentsTests {
    private func withArgv<T>(
        _ strings: [String],
        _ body: (UnsafeRawPointer, [UnsafeMutablePointer<UInt8>]) throws -> T
    ) rethrows -> T {
        let buffers = strings.map { text -> UnsafeMutablePointer<UInt8> in
            let bytes = Array(text.utf8) + [0]
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bytes.count)
            bytes.withUnsafeBufferPointer { buffer.initialize(from: $0.baseAddress!, count: $0.count) }
            return buffer
        }
        let vector = UnsafeMutablePointer<UnsafePointer<UInt8>?>.allocate(capacity: buffers.count + 1)
        vector.initialize(repeating: nil, count: buffers.count + 1)
        for (index, buffer) in buffers.enumerated() { vector[index] = UnsafePointer(buffer) }
        defer {
            vector.deinitialize(count: buffers.count + 1)
            vector.deallocate()
            for buffer in buffers { buffer.deallocate() }
        }
        return try body(UnsafeRawPointer(vector), buffers)
    }

    private func strings(_ raw: Int) throws -> [String] {
        let box = try #require(runtimeArrayBox(from: raw))
        return try box.elements.map { element in
            #expect(element != 0)
            #expect(runtimeStringBox(fromRaw: element) != nil)
            return try #require(runtimeStringFromRaw(element))
        }
    }

    @Test
    func zeroArgcAndProgramOnlyProduceTypedEmptyArrays() throws {
        let zero = __kk_process_args_from_argv(0, nil)
        let programOnly = withArgv(["/tmp/program"]) { argv, _ in
            __kk_process_args_from_argv(1, argv)
        }
        let negative = __kk_process_args_from_argv(Int32.min, nil)
        let defensiveNil = __kk_process_args_from_argv(2, nil)
        for raw in [zero, programOnly, negative, defensiveNil] {
            #expect(try strings(raw).isEmpty)
            #expect(runtimeArrayHasType(rawValue: raw, typeID: runtimeStableNominalTypeID(fqName: "kotlin.Array")))
        }
    }

    @Test
    func dropsProgramNameButPreservesEmptyAndUnicodeArguments() throws {
        let expected = ["", "alpha", "日本語", "😀", "e\u{301}", "a b;\"'$()`[]{}"]
        let raw = withArgv(["program"] + expected) { argv, _ in
            __kk_process_args_from_argv(Int32(expected.count + 1), argv)
        }
        #expect(try strings(raw) == expected)
        let box = try #require(runtimeArrayBox(from: raw))
        let emoji = try #require(runtimeStringBox(fromRaw: box[3]))
        let decomposed = try #require(runtimeStringBox(fromRaw: box[4]))
        #expect(emoji.utf16CodeUnits == [0xD83D, 0xDE00])
        #expect(decomposed.utf16CodeUnits == [0x0065, 0x0301])
    }

    @Test
    func processArgumentArraysAreAcceptedByArrayToListBridges() throws {
        for expected in [[], ["alpha", "日本語"]] {
            let raw = withArgv(["program"] + expected) { argv, _ in
                __kk_process_args_from_argv(Int32(expected.count + 1), argv)
            }
            for listRaw in [kk_array_asList(raw), kk_array_toList(raw)] {
                let list = try #require(runtimeListBox(from: listRaw))
                #expect(list.values.compactMap { runtimeStringFromRaw($0.legacyRawValue) } == expected)
            }
        }
    }

    @Test
    func arrayAndStringValuesOutliveBorrowedArgvStorage() throws {
        let raw = try withArgv(["program", "original"]) { argv, buffers in
            let result = __kk_process_args_from_argv(2, argv)
            // Mutate the foreign memory immediately after conversion.
            buffers[1][0] = UInt8(ascii: "X")
            let preservedStrings = try strings(result)
            #expect(preservedStrings == ["original"])
            return result
        }
        // Both the vector and C-string buffers have been freed at this point.
        #expect(try strings(raw) == ["original"])
    }

    @Test
    func startupBridgeUsesExactCWidthsWithoutThrownParameter() throws {
        let specs = RuntimeABISpec.allFunctions.filter { $0.name == "__kk_process_args_from_argv" }
        #expect(specs.count == 1)
        let spec = try #require(specs.first)
        #expect(spec.parameters == [
            RuntimeABIParameter(name: "argc", type: .int32),
            RuntimeABIParameter(name: "argv", type: .nullableConstRawPointer),
        ])
        #expect(spec.returnType == .intptr)
        #expect(!spec.isThrowing)
    }
}
#endif
