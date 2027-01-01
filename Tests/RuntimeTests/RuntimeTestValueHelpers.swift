import Foundation
@testable import Runtime
import Testing

/// Write UTF-8 into a unique temporary file; the caller owns cleanup.
func runtimeTestWriteTemporaryUTF8File(contents: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try contents.write(to: url, atomically: true, encoding: .utf8)
    return url
}

func runtimeTestStringValue(_ raw: Int) -> String {
    extractString(from: UnsafeMutableRawPointer(bitPattern: raw)) ?? ""
}

/// Borrow UTF-8 bytes only for the duration of the synchronous fixture body.
func withRuntimeTestScopedFlatString<T>(
    _ value: String,
    _ body: (UnsafePointer<UInt8>?, Int, Int, Int) -> T
) -> T {
    Array(value.utf8).withUnsafeBufferPointer { buffer in
        body(buffer.baseAddress, value.unicodeScalars.count, value.utf8.count, 0)
    }
}

func runtimeTestMakeArray(_ elements: [Int]) -> Int {
    let arrayRaw = kk_array_new(elements.count)
    var thrown = 0
    for (index, element) in elements.enumerated() {
        _ = kk_array_set(arrayRaw, index, element, &thrown)
        #expect(thrown == 0)
    }
    return arrayRaw
}

func runtimeTestMakeList(_ elements: [Int]) -> Int {
    let arrayRaw = runtimeTestMakeArray(elements)
    // `kk_list_of` freezes its box (#11376); tests mutate these lists, so
    // build through the non-freezing ArrayList bridge instead.
    return kk_array_list_of(arrayRaw, elements.count)
}

func makeByteArray(_ bytes: [Int]) -> Int {
    let array = kk_array_new(bytes.count)
    for (index, byte) in bytes.enumerated() {
        _ = kk_array_set(array, index, byte, nil)
    }
    return array
}

func makeByteArray(length: Int) -> Int {
    kk_array_new(length)
}

func throwableBox(from handle: Int) -> RuntimeThrowableBox? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: handle) else {
        return nil
    }
    return tryCast(ptr, to: RuntimeThrowableBox.self)
}

// Mirrors RuntimeTypeCheckToken's encoding.
func nominalTypeToken(for fqName: String) -> Int {
    let nominalBase: Int64 = 6
    let payloadShift: Int64 = 9
    let typeID = runtimeStableNominalTypeID(fqName: fqName)
    return Int(nominalBase | (typeID << payloadShift))
}

func capturePrintln(_ block: () -> Void) -> String {
    let pipe = Pipe()
    let savedFD = dup(STDOUT_FILENO)
    fflush(nil)
    dup2(pipe.fileHandleForWriting.fileDescriptor, STDOUT_FILENO)
    block()
    fflush(nil)
    dup2(savedFD, STDOUT_FILENO)
    close(savedFD)
    pipe.fileHandleForWriting.closeFile()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
}

func requireThrownBox(_ thrown: Int) throws -> RuntimeThrowableBox {
    let ptr = try #require(
        UnsafeMutableRawPointer(bitPattern: thrown),
        "thrown channel value is not a valid pointer"
    )
    return try #require(
        tryCast(ptr, to: RuntimeThrowableBox.self),
        "thrown value must be a RuntimeThrowableBox"
    )
}

func runtimeString(_ raw: Int) -> String {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw),
          let box = tryCast(ptr, to: RuntimeStringBox.self)
    else {
        return ""
    }
    return box.value
}

func runtimeString(_ text: String) -> Int {
    text.withCString { cstr in
        cstr.withMemoryRebound(to: UInt8.self, capacity: text.utf8.count) { ptr in
            Int(bitPattern: kk_string_from_utf8(ptr, Int32(text.utf8.count)))
        }
    }
}

/// Exercise the UTF-8 C bridge with at least one byte of rebound capacity, even when the input is empty.
func runtimeTestStringRawWithNonemptyBuffer(_ value: String) -> Int {
    value.withCString { cstr in
        cstr.withMemoryRebound(to: UInt8.self, capacity: max(1, value.utf8.count)) { ptr in
            Int(bitPattern: kk_string_from_utf8(ptr, Int32(value.utf8.count)))
        }
    }
}

func stringValue(_ raw: Int) -> String {
    extractString(from: UnsafeMutableRawPointer(bitPattern: raw)) ?? ""
}

/// Obtain the runtime-registered flat string and pass its actual fields to the fixture body.
func withRuntimeTestRegisteredFlatString<T>(
    _ value: String,
    _ body: (UnsafePointer<UInt8>?, Int, Int, Int) -> T
) -> T {
    var length = 0
    var byteCount = 0
    var hash = 0
    let data = runtimeRegisterFlatString(
        value,
        outLength: &length,
        outByteCount: &byteCount,
        outHash: &hash
    )
    let constData = data.map { UnsafePointer($0) }
    return body(constData, length, byteCount, hash)
}

func makeLocale(language: String, country: String) -> Int {
    var languageLength = 0
    var languageByteCount = 0
    var languageHash = 0
    let languageData = runtimeRegisterFlatString(
        language,
        outLength: &languageLength,
        outByteCount: &languageByteCount,
        outHash: &languageHash
    )

    var countryLength = 0
    var countryByteCount = 0
    var countryHash = 0
    let countryData = runtimeRegisterFlatString(
        country,
        outLength: &countryLength,
        outByteCount: &countryByteCount,
        outHash: &countryHash
    )

    return __kk_locale_new_language_country_flat(
        languageData.map { UnsafePointer($0) },
        languageLength,
        languageByteCount,
        languageHash,
        countryData.map { UnsafePointer($0) },
        countryLength,
        countryByteCount,
        countryHash
    )
}

func runtimeTestListElements(_ listRaw: Int) -> [Int] {
    let size = kk_list_size(listRaw)
    if size <= 0 {
        return []
    }
    return (0 ..< size).map { index in
        kk_list_get(listRaw, index)
    }
}

/// File-backed fixture for exercising production OutputStream sink bridges.
final class RuntimeFileHandleOutputStreamSink: RuntimeOutputStreamSink {
    private let fileHandle: FileHandle
    private var closed: Bool

    init(fileHandle: FileHandle) {
        self.fileHandle = fileHandle
        self.closed = false
    }

    func write(_ data: Data) throws {
        guard !closed else { return }
        try fileHandle.write(contentsOf: data)
    }

    func flush() throws {
        guard !closed else { return }
        try fileHandle.synchronize()
    }

    func close() {
        guard !closed else { return }
        try? fileHandle.close()
        closed = true
    }

    func closeThrowing() throws {
        guard !closed else { return }
        defer { closed = true }
        try fileHandle.close()
    }

}

func withTestTypeInfo(
    fieldOffsets: [UInt32],
    body: (UnsafePointer<KTypeInfo>) -> Void
) {
    let typeName = Array("Test.Type\0".utf8).map(CChar.init)
    let offsetStorage = fieldOffsets.isEmpty ? [UInt32(0)] : fieldOffsets
    var emptyVtableEntry = UnsafeRawPointer(bitPattern: 0x1)!

    typeName.withUnsafeBufferPointer { nameBuffer in
        offsetStorage.withUnsafeBufferPointer { offsetBuffer in
            withUnsafePointer(to: &emptyVtableEntry) { vtablePointer in
                var typeInfo = KTypeInfo(
                    fqName: nameBuffer.baseAddress!,
                    instanceSize: 0,
                    fieldCount: UInt32(fieldOffsets.count),
                    fieldOffsets: offsetBuffer.baseAddress!,
                    vtableSize: 0,
                    vtable: vtablePointer,
                    itable: nil,
                    gcDescriptor: nil
                )
                withUnsafePointer(to: &typeInfo, body)
            }
        }
    }
}

func withDummyTypeInfo(_ body: (UnsafeRawPointer) -> Void) {
    withTestTypeInfo(fieldOffsets: []) { typeInfoPtr in
        body(UnsafeRawPointer(typeInfoPtr))
    }
}
