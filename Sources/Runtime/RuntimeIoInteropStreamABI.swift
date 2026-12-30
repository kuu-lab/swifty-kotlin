import Foundation

private func ioInteropInput(_ raw: Int) -> RuntimeInputStreamBox? {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(pointer, to: RuntimeInputStreamBox.self)
}

private func ioInteropOutput(_ raw: Int) -> RuntimeOutputStreamBox? {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(pointer, to: RuntimeOutputStreamBox.self)
}

@_cdecl("__kk_input_stream_read_range")
public func __kk_input_stream_read_range(
    _ stream: Int, _ bytes: Int, _ offset: Int, _ count: Int, _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown, defaultOnFailure: -1) {
        if let buffered = runtimeBufferedInputStreamBox(from: stream) {
            return try buffered.readCheckedRange(bytes, offset: offset, count: count)
        }
        if let callback = runtimeKotlinInputStream(from: stream) {
            return callback.readRange(bytes, offset, count, outThrown)
        }
        if let pointer = UnsafeMutableRawPointer(bitPattern: stream),
           let sequence = tryCast(pointer, to: RuntimeSequenceInputStreamBox.self) {
            return sequence.readRange(bytes, offset, count, outThrown)
        }
        if let source = RuntimeSourceInputStream(raw: stream) {
            return try source.readDefaultRange(bytes, offset: offset, count: count)
        }
        guard let input = ioInteropInput(stream) else {
            fatalError("KSwiftK panic: invalid InputStream handle")
        }
        let array = runtimeArrayBox(from: bytes)
        let list = runtimeListBox(from: bytes)
        guard let size = array?.count ?? list?.count else {
            throw RuntimeThrownHandle(runtimeAllocateIllegalArgumentException(message: "expected ByteArray"))
        }
        guard offset >= 0, count >= 0, offset <= size - count else {
            let message = input.isByteArrayBacked && array != nil
                ? "Range [\(offset), \(offset) + \(count)) out of bounds for length \(size)"
                : "offset/count out of bounds"
            throw RuntimeThrownHandle(runtimeAllocateIndexOutOfBoundsException(message: message))
        }
        if let array, let copied = input.readByteArrayRange(into: array, offset: offset, count: count) {
            return copied
        }
        if count == 0 { return input.emptyReadResult() }
        if let chunked = input as? RuntimeChunkedInputStream {
            let chunk = chunked.readChunk(count)
            for (index, value) in chunk.enumerated() {
                let byte = Int(Int8(truncatingIfNeeded: value))
                if let array { array[offset + index] = byte }
                else { list?[offset + index] = byte }
            }
            runtimePropagateInputStreamError(input, outThrown)
            return chunk.isEmpty ? -1 : chunk.count
        }
        var copied = 0
        while copied < count {
            let value = input.readByte()
            if value == -1 { break }
            let byte = Int(Int8(truncatingIfNeeded: value))
            if let array { array[offset + copied] = byte }
            else { list?[offset + copied] = byte }
            copied += 1
        }
        runtimePropagateInputStreamError(input, outThrown)
        return copied == 0 ? -1 : copied
    }
}

@_cdecl("__kk_output_stream_write_range")
public func __kk_output_stream_write_range(
    _ stream: Int, _ bytes: Int, _ offset: Int, _ count: Int, _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let output = ioInteropOutput(stream) else {
            fatalError("KSwiftK panic: invalid OutputStream handle")
        }
        do {
            if try output.writeKotlinRange(bytes, offset: offset, count: count) { return 0 }
            let array = runtimeArrayBox(from: bytes)
            let list = runtimeListBox(from: bytes)
            guard let size = array?.count ?? list?.count else {
                outThrown?.pointee = runtimeAllocateIllegalArgumentException(message: "expected ByteArray")
                return 0
            }
            guard offset >= 0, count >= 0, offset <= size - count else {
                let message = output.byteArraySink != nil && array != nil
                    ? "Range [\(offset), \(offset) + \(count)) out of bounds for length \(size)"
                    : "offset/count out of bounds"
                outThrown?.pointee = runtimeAllocateIndexOutOfBoundsException(message: message)
                return 0
            }
            let values = (offset ..< offset + count).map { array?[$0] ?? kk_unbox_int(list?[$0] ?? 0) }
            try output.writeBytes(values)
        } catch let error as RuntimeKotlinThrownError {
            throw RuntimeThrownHandle(error.thrownRaw)
        } catch {
            throw RuntimeThrownHandle(runtimeAllocateIOException(message: error.localizedDescription))
        }
        return 0
    }
}

// The native storage helpers are internal; these checked bridges are the ABI
// entry points and propagate callback errors.
@_cdecl("__kk_input_stream_available_throwing")
public func __kk_input_stream_available_throwing(_ stream: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        if let buffered = runtimeBufferedInputStreamBox(from: stream) { return try buffered.availableChecked() }
        if let callback = runtimeKotlinInputStream(from: stream) { return callback.available(outThrown) }
        if let pointer = UnsafeMutableRawPointer(bitPattern: stream),
           let sequence = tryCast(pointer, to: RuntimeSequenceInputStreamBox.self) { return sequence.available(outThrown) }
        if RuntimeSourceInputStream(raw: stream) != nil { return 0 }
        return runtimeInputStreamAvailable(stream)
    }
}

@_cdecl("__kk_input_stream_close_throwing")
public func __kk_input_stream_close_throwing(_ stream: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        if let buffered = runtimeBufferedInputStreamBox(from: stream) { try buffered.closeChecked(); return 0 }
        if let callback = runtimeKotlinInputStream(from: stream) {
            callback.close(outThrown)
            return 0
        }
        if let pointer = UnsafeMutableRawPointer(bitPattern: stream),
           let sequence = tryCast(pointer, to: RuntimeSequenceInputStreamBox.self) { sequence.close(outThrown); return 0 }
        if RuntimeSourceInputStream(raw: stream) != nil { return 0 }
        return runtimeInputStreamClose(stream)
    }
}

@_cdecl("__kk_output_stream_close_throwing")
public func __kk_output_stream_close_throwing(_ stream: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let output = ioInteropOutput(stream) else { fatalError("KSwiftK panic: invalid OutputStream handle") }
        do { try output.closeThrowing() }
        catch let error as RuntimeKotlinThrownError { throw RuntimeThrownHandle(error.thrownRaw) }
        catch { throw RuntimeThrownHandle(runtimeAllocateIOException(message: error.localizedDescription)) }
        return 0
    }
}

@_cdecl("__kk_buffered_writer_close_throwing")
public func __kk_buffered_writer_close_throwing(_ writer: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    runtimeThrowingBridge(outThrown) {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: writer) else {
            fatalError("KSwiftK panic: invalid Writer handle")
        }
        if let stringWriter = tryCast(pointer, to: RuntimeStringWriterBox.self) {
            do { try stringWriter.closeThrowing() }
            catch let failure as RuntimeKotlinThrownError { throw RuntimeThrownHandle(failure.thrownRaw) }
            catch { throw RuntimeThrownHandle(runtimeAllocateIOException(message: error.localizedDescription)) }
            return 0
        }
        guard let box = tryCast(pointer, to: RuntimeBufferedWriterBox.self) else {
            fatalError("KSwiftK panic: invalid Writer handle")
        }
        do { try box.closeThrowing() }
        catch let failure as RuntimeKotlinThrownError { throw RuntimeThrownHandle(failure.thrownRaw) }
        catch { throw RuntimeThrownHandle(runtimeAllocateIOException(message: error.localizedDescription)) }
        return 0
    }
}

@_cdecl("__kk_sequence_input_stream_available_throwing")
public func __kk_sequence_input_stream_available_throwing(_ stream: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    __kk_input_stream_available_throwing(stream, outThrown)
}
@_cdecl("__kk_sequence_input_stream_close_throwing")
public func __kk_sequence_input_stream_close_throwing(_ stream: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    __kk_input_stream_close_throwing(stream, outThrown)
}
