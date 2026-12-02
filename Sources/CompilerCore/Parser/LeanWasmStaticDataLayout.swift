package enum LeanWasmStaticDataLayout {
    package struct Placement: Equatable {
        package let offset: Int64
        package let nextCursor: Int64
    }

    package struct Heap: Equatable {
        package let base: Int64
        package let pages: Int
    }

    package static func place(cursor: Int64, length: Int) -> Placement? {
        guard let cursor = UInt64(exactly: cursor),
              let length = UInt64(exactly: length),
              let packed = LeanParser.placeWasmStaticData(cursor: cursor, length: length),
              packed != UInt64.max
        else { return nil }
        return Placement(
            offset: Int64(UInt32(truncatingIfNeeded: packed)),
            nextCursor: Int64(packed >> 32)
        )
    }

    package static func finish(cursor: Int64) -> Heap? {
        guard let cursor = UInt64(exactly: cursor),
              let packed = LeanParser.finishWasmStaticData(cursor: cursor),
              packed != UInt64.max
        else { return nil }
        return Heap(base: Int64(UInt32(truncatingIfNeeded: packed)), pages: Int(packed >> 32))
    }
}
