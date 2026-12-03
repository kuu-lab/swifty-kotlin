struct CaptureVarianceInput: Equatable {
    let outer: UInt8
    let inner: UInt8
}
struct CaptureVarianceResult: Equatable {
    let tag: UInt8
}
struct CaptureVarianceScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_56628913fce86da9") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: CaptureVarianceInput) -> CaptureVarianceResult? {
        let raw = entry(row.outer, row.inner)
        guard raw != .max else { return nil }
        return CaptureVarianceResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}

struct LeanScalarBindings: Sendable {
    let captureVariance: CaptureVarianceScalar
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let captureVariance = CaptureVarianceScalar(resolve: resolve) else { return nil }
        self.captureVariance = captureVariance
    }
}
