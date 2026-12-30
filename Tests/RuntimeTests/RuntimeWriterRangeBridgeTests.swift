#if canImport(Testing)
@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeWriterRangeBridgeTests {
    private func chars(_ units: [UInt16]) -> Int {
        let raw = kk_array_new(units.count)
        for (index, unit) in units.enumerated() {
            _ = kk_array_set(raw, index, Int(unit), nil)
        }
        return raw
    }

    @Test(arguments: [false, true])
    func checkedRangePreservesUTF16AndClosedOrdering(buffered: Bool) throws {
        let stringWriter = __kk_string_writer_new_default()
        var thrown = -1
        let writer = buffered ? __kk_writer_buffered(stringWriter, 1, &thrown) : stringWriter
        if buffered { #expect(thrown == 0) }
        let data = chars([0x0041, 0xD83D, 0xDE00, 0xD800, 0x0042])
        #expect(__kk_buffered_writer_write_range(writer, data, 1, 3, &thrown) == 0)
        #expect(thrown == 0)
        #expect(__kk_buffered_writer_flush(writer, &thrown) == 0)
        #expect(thrown == 0)
        let expected: [UInt16] = [0xD83D, 0xDE00, 0xD800]
        #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(stringWriter)) == expected)
        #expect(__kk_buffered_writer_write_range(writer, data, 5, 0, &thrown) == 0)
        #expect(thrown == 0)
        for (offset, length) in [(-1, 1), (0, -1), (5, 1), (Int.max, 1), (0, Int.max)] {
            #expect(__kk_buffered_writer_write_range(writer, data, offset, length, &thrown) == 0)
            let failure = try #require(runtimeThrowableBox(from: thrown))
            #expect(runtimeThrowableBoxHasExactType(failure, RuntimeIndexOutOfBoundsExceptionBox.self))
            #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(stringWriter)) == expected)
        }
        _ = __kk_buffered_writer_close_throwing(writer, &thrown)
        #expect(thrown == 0)
        _ = __kk_buffered_writer_write_range(writer, data, -1, 1, &thrown)
        let failure = try #require(runtimeThrowableBox(from: thrown))
        if buffered {
            #expect(runtimeThrowableBoxHasExactType(failure, RuntimeIOExceptionBox.self))
            _ = __kk_buffered_writer_write_range(writer, data, 5, 0, &thrown)
            let closed = try #require(runtimeThrowableBox(from: thrown))
            #expect(runtimeThrowableBoxHasExactType(closed, RuntimeIOExceptionBox.self))
        } else {
            #expect(runtimeThrowableBoxHasExactType(failure, RuntimeIndexOutOfBoundsExceptionBox.self))
            _ = __kk_buffered_writer_write_range(writer, data, 4, 1, &thrown)
            #expect(thrown == 0)
            #expect(runtimeStringUTF16CodeUnits(__kk_string_writer_to_string(stringWriter)) == expected + [0x0042])
        }
    }

    private final class RetryWriter: RuntimeJavaWriter {
        var writes = 0
        var values: [String] = []

        func write(_ text: String) throws {
            writes += 1
            if writes == 1 {
                throw RuntimeKotlinThrownError(thrownRaw: runtimeAllocateIOException(message: "first write"))
            }
            values.append(text)
        }
        func flush() throws {}
        func closeThrowing() throws {}
    }

    @Test
    func emptyRangeDoesNotRetryPreviouslyFailedPendingBuffer() throws {
        let upstream = RetryWriter()
        let handle = runtimeRegisterJavaWriter(RuntimeBufferedWriterBox(writer: upstream, bufferSize: 1),
            fqName: "java.io.BufferedWriter", parentFQName: "java.io.Writer")
        let data = chars([0x0041])
        var thrown = -1
        _ = __kk_buffered_writer_write_range(handle, data, 0, 1, &thrown)
        let failure = try #require(runtimeThrowableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(failure, RuntimeIOExceptionBox.self))
        #expect(upstream.writes == 1)
        #expect(upstream.values.isEmpty)
        _ = __kk_buffered_writer_write_range(handle, data, 1, 0, &thrown)
        #expect(thrown == 0)
        #expect(upstream.writes == 1)
        _ = __kk_buffered_writer_flush(handle, &thrown)
        #expect(thrown == 0)
        #expect(upstream.writes == 2)
        #expect(upstream.values == ["A"])
        _ = __kk_buffered_writer_close_throwing(handle, &thrown)
        #expect(thrown == 0)
    }
}
#endif
