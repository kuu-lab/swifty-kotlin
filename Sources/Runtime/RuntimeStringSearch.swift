@_cdecl("__kk_string_search_flat")
public func __kk_string_search_flat(
    _ data: UnsafePointer<UInt8>?, _ length: Int, _ byteCount: Int, _ hash: Int,
    _ needleData: UnsafePointer<UInt8>?, _ needleLength: Int, _ needleByteCount: Int, _ needleHash: Int,
    _ startIndex: Int, _ backwardsRaw: Int
) -> Int {
    let backwards = backwardsRaw != 0
    if length == byteCount, needleLength == needleByteCount,
       byteCount >= 0, needleByteCount >= 0, let data, let needleData {
        return runtimeIndexOfKotlinUnits(
            UnsafeBufferPointer(start: data, count: byteCount),
            needle: UnsafeBufferPointer(start: needleData, count: needleByteCount),
            start: startIndex, backwards: backwards
        )
    }
    func units(_ pointer: UnsafePointer<UInt8>?, _ size: Int, _ bytes: Int, _ hash: Int) -> [UInt16] {
        runtimeFlatStringRegisteredUTF16CodeUnits(data: pointer) ?? runtimeKotlinStringUTF16CodeUnits(
            runtimeStringFromFlatFields(data: pointer, length: size, byteCount: bytes, hash: hash)
        )
    }
    return runtimeIndexOfKotlinUnits(
        units(data, length, byteCount, hash),
        needle: units(needleData, needleLength, needleByteCount, needleHash),
        start: startIndex, backwards: backwards
    )
}

private func runtimeIndexOfKotlinUnits<C: RandomAccessCollection>(
    _ source: C, needle: C, start: Int, backwards: Bool
) -> Int where C.Index == Int, C.Element: Equatable {
    let count = needle.count
    let last = source.count - count
    let position = backwards ? min(start, last) : max(start, 0)
    if count == 0 { return backwards ? max(position, -1) : min(position, last) }
    guard position >= 0, position <= last else { return -1 }

    if count == 1 {
        if backwards { return source[...position].lastIndex(of: needle[0]) ?? -1 }
        return source[position...].firstIndex(of: needle[0]) ?? -1
    }

    let step = backwards ? -1 : 1
    var cursor = backwards ? position + count - 1 : position
    let end = backwards ? -1 : source.count
    func unit(_ offset: Int) -> C.Element {
        needle[backwards ? count - 1 - offset : offset]
    }
    var prefixLengths = [Int](repeating: 0, count: count)
    var matched = 0
    for i in 1..<count {
        while matched > 0, unit(i) != unit(matched) { matched = prefixLengths[matched - 1] }
        if unit(i) == unit(matched) { matched += 1 }
        prefixLengths[i] = matched
    }
    matched = 0
    while cursor != end {
        let value = source[cursor]
        while matched > 0, value != unit(matched) { matched = prefixLengths[matched - 1] }
        if value == unit(matched) {
            matched += 1
            if matched == count { return backwards ? cursor : cursor - count + 1 }
        }
        cursor += step
    }
    return -1
}
