// Bulk CharArray <-> String primitives for pure-Kotlin text code (the
// kotlin.text.StringBuilder CharArray buffer in particular). A per-element
// `kk_array_get`/`kk_array_set` loop takes the array lock and a GC
// bookkeeping pass for every UTF-16 unit; these move a whole range under one
// lock. Callers validate bounds in Kotlin, so the bridges do not throw.
//
// CharArray elements are UTF-16 code units stored raw (kk_array_set stores
// the unboxed Char), but values written by older paths may be RuntimeCharBox
// handles; anything outside the UTF-16 range is decoded through kk_unbox_char.

@inline(__always)
func runtimeCharArrayUnit(_ raw: Int) -> UInt16 {
    if raw >= 0, raw <= 0xFFFF {
        return UInt16(raw)
    }
    return UInt16(truncatingIfNeeded: kk_unbox_char(raw))
}

/// Shared lossless UTF-16 conversion for already validated array ranges.
func runtimeCharArrayRangeText(_ array: RuntimeArrayBox, range: Range<Int>) -> String {
    runtimeKotlinStringFromUTF16CodeUnits(array.rawValues(in: range).map(runtimeCharArrayUnit))
}

/// `chars[startIndex, endIndex)` as a String, preserving lone surrogates.
@_cdecl("__kk_chararray_range_to_string")
public func __kk_chararray_range_to_string(_ arrayRaw: Int, _ startIndex: Int, _ endIndex: Int) -> Int {
    guard let array = runtimeArrayBox(from: arrayRaw), startIndex < endIndex else {
        return runtimeMakeStringRaw("")
    }
    return runtimeMakeStringRaw(runtimeCharArrayRangeText(array, range: startIndex ..< endIndex))
}

/// Copies `string[startIndex, endIndex)` into `destination` at `destinationOffset`.
@_cdecl("__kk_string_copy_into_chararray")
public func __kk_string_copy_into_chararray(
    _ stringRaw: Int,
    _ startIndex: Int,
    _ endIndex: Int,
    _ destinationRaw: Int,
    _ destinationOffset: Int
) -> Int {
    guard startIndex < endIndex, let destination = runtimeArrayBox(from: destinationRaw) else { return 0 }
    let units = runtimeStringUTF16CodeUnits(stringRaw)
    destination.setRawValues(units[startIndex ..< endIndex].lazy.map { Int($0) }, startingAt: destinationOffset)
    return 0
}

/// System.arraycopy for CharArray: copies `length` units, overlap-safe.
@_cdecl("__kk_chararray_copy_range")
public func __kk_chararray_copy_range(
    _ sourceRaw: Int,
    _ sourceOffset: Int,
    _ destinationRaw: Int,
    _ destinationOffset: Int,
    _ length: Int
) -> Int {
    guard length > 0,
          let source = runtimeArrayBox(from: sourceRaw),
          let destination = runtimeArrayBox(from: destinationRaw)
    else { return 0 }
    // Snapshot first so an overlapping move within one array reads the
    // original units (memmove semantics).
    let units = source.rawValues(in: sourceOffset ..< sourceOffset + length)
    destination.setRawValues(units, startingAt: destinationOffset)
    return 0
}
