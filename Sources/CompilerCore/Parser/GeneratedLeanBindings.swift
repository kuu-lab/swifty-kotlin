struct BoxingDecisionInput: Equatable {
    let sourceCategory: UInt64
    let sourcePrimitive: UInt64
    let targetIsPrimitiveNonNull: Bool
    let targetPrimitive: UInt64
    let targetIsPrimitiveNullable: Bool
    let targetIsNonNullStringStruct: Bool
}
struct BoxingDecisionResult: Equatable {
    let unbox: Bool
    let boxForCopy: Bool
}
extension BoxingDecisionInput: LeanWordRequest {
    static let key: UInt64 = 16804026629742304917
    static let inputWidth = 6
    static let outputWidth = 2
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.sourceCategory)
        words[start + 1] = UInt64(self.sourcePrimitive)
        words[start + 2] = self.targetIsPrimitiveNonNull ? 1 : 0
        words[start + 3] = UInt64(self.targetPrimitive)
        words[start + 4] = self.targetIsPrimitiveNullable ? 1 : 0
        words[start + 5] = self.targetIsNonNullStringStruct ? 1 : 0
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> BoxingDecisionResult {
        BoxingDecisionResult(unbox: words[start + 0] == 1, boxForCopy: words[start + 1] == 1)
    }
}
struct PoolPlacementInput: Equatable {
    let occupied: UInt16
    let existing: UInt16
    let tag: UInt8
}
struct PoolPlacementResult: Equatable {
    let index: UInt16
    let slots: UInt8
}
struct PoolPlacementScalar: Sendable {
    private typealias Entry = @convention(c) (UInt16, UInt16, UInt8) -> UInt32
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_02719ffed554c847") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: PoolPlacementInput) -> PoolPlacementResult? {
        let raw = entry(row.occupied, row.existing, row.tag)
        guard raw != .max else { return nil }
        return PoolPlacementResult(index: UInt16(truncatingIfNeeded: raw), slots: UInt8(truncatingIfNeeded: raw >> 16))
    }
}

struct LeanScalarBindings: Sendable {
    let poolPlacement: PoolPlacementScalar
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let poolPlacement = PoolPlacementScalar(resolve: resolve) else { return nil }
        self.poolPlacement = poolPlacement
    }
}
