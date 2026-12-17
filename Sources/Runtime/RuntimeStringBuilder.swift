// `kotlin.text.StringBuilder` is a pure-Kotlin stdlib class
// (Sources/CompilerCore/Stdlib/kotlin/text/StringBuilder.kt) backed by a
// CharArray buffer. What remains here is a compiler-internal concatenation
// buffer used only by synthesized `toString()` bodies — data classes
// (DataEnumSealedSynthesisPass+DataClassMethods) and Lombok `@ToString`
// (KIRLoweringDriver+ModuleLowering+ClassDecl+Lombok). The handle never
// escapes that generated code: it is created, appended to and converted to a
// String within one function, so it needs no Kotlin type registration.
// The native emitter has flat-string fast paths for these symbols
// (NativeEmitter+FlatRuntimeCallSpecs) and the Wasm backend provides its own
// implementations (WasmEmitter+Runtime).
final class RuntimeSyntheticToStringBuffer {
    var units: [UInt16]

    init(_ initial: String) {
        units = runtimeKotlinStringUTF16CodeUnits(initial)
    }

    func append(_ value: String) {
        runtimeAppendKotlinUTF16CodeUnits(of: value, to: &units)
    }

    var stringValue: String {
        runtimeKotlinStringFromUTF16CodeUnits(units)
    }
}

private func runtimeSyntheticToStringBuffer(from raw: Int) -> RuntimeSyntheticToStringBuffer? {
    guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(ptr, to: RuntimeSyntheticToStringBuffer.self)
}

private func runtimeSyntheticToStringAppend(_ bufferRaw: Int, value: String) -> Int {
    runtimeSyntheticToStringBuffer(from: bufferRaw)?.append(value)
    return bufferRaw
}

@_cdecl("__kk_string_builder_new_from_string_flat")
public func __kk_string_builder_new_from_string_flat(
    _ data: UnsafePointer<UInt8>?,
    _ length: Int,
    _ byteCount: Int,
    _ hash: Int
) -> Int {
    registerRuntimeObject(RuntimeSyntheticToStringBuffer(
        runtimeStringFromFlatFields(data: data, length: length, byteCount: byteCount, hash: hash)
    ))
}

@_cdecl("__kk_string_builder_append_obj")
public func __kk_string_builder_append_obj(_ sbRaw: Int, _ valueRaw: Int) -> Int {
    runtimeSyntheticToStringAppend(sbRaw, value: runtimeElementToString(valueRaw))
}

@_cdecl("__kk_string_builder_append_obj_flat")
public func __kk_string_builder_append_obj_flat(
    _ sbRaw: Int,
    _ data: UnsafePointer<UInt8>?,
    _ length: Int,
    _ byteCount: Int,
    _ hash: Int
) -> Int {
    let value = data == nil
        ? "null"
        : runtimeStringFromFlatFields(data: data, length: length, byteCount: byteCount, hash: hash)
    return runtimeSyntheticToStringAppend(sbRaw, value: value)
}

@_cdecl("__kk_string_builder_toString")
public func __kk_string_builder_toString(_ sbRaw: Int) -> Int {
    runtimeMakeStringRaw(runtimeSyntheticToStringBuffer(from: sbRaw)?.stringValue ?? "")
}
