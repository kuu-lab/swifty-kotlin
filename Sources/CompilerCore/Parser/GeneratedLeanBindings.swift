struct CaptureVarianceInput: Equatable {
    let outer: UInt8
    let inner: UInt8
}
struct CaptureVarianceResult: Equatable {
    let tag: UInt8
}
struct GlbDecisionInput: Equatable {
    let isEmpty: UInt8
    let allEqual: UInt8
    let containsNothing: UInt8
    let containsNullableNothing: UInt8
    let nullableNothingSubsumesAll: UInt8
}
struct GlbDecisionResult: Equatable {
    let tag: UInt8
}
struct LubNullabilityInput: Equatable {
    let anyMarked: UInt8
    let anyCapable: UInt8
    let baseCapable: UInt8
}
struct LubNullabilityResult: Equatable {
    let tag: UInt8
}
struct NullabilitySubtypeInput: Equatable {
    let lhs: UInt8
    let rhs: UInt8
}
struct NullabilitySubtypeResult: Equatable {
    let tag: UInt8
}
struct ProjectionSubtypeInput: Equatable {
    let lhs: UInt8
    let rhs: UInt8
    let oracleForward: UInt8
    let oracleBackward: UInt8
}
struct ProjectionSubtypeResult: Equatable {
    let tag: UInt8
}
struct NominalAlignmentInput: Equatable {
    let nullabilityOk: UInt8
    let sameSymbol: UInt8
    let reachable: UInt8
}
struct NominalAlignmentResult: Equatable {
    let tag: UInt8
}
struct SafeMemberCallInput: Equatable {
    let lateinitForm: UInt8
    let scopeFunction: UInt8
    let noArgs: UInt8
    let constCallee: UInt8
    let receiverNonNullable: UInt8
}
struct SafeMemberCallResult: Equatable {
    let tag: UInt8
}
struct ClosureCapturePlanInput: Equatable {
    let captureCount: UInt16
    let captureIndex: UInt16
}
struct ClosureCapturePlanResult: Equatable {
    let encoded: UInt64
}
extension ClosureCapturePlanInput: LeanWordRequest {
    static let key: UInt64 = 9763072383163148525
    static let inputWidth = 2
    static let outputWidth = 1
    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {
        words[start + 0] = UInt64(self.captureCount)
        words[start + 1] = UInt64(self.captureIndex)
    }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> ClosureCapturePlanResult {
        ClosureCapturePlanResult(encoded: words[start + 0])
    }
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
struct GlbDecisionScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_f74c627c79b6e02c") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: GlbDecisionInput) -> GlbDecisionResult? {
        let raw = entry(row.isEmpty, row.allEqual, row.containsNothing, row.containsNullableNothing, row.nullableNothingSubsumesAll)
        guard raw != .max else { return nil }
        return GlbDecisionResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct LubNullabilityScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_8341ac612a0e6e62") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: LubNullabilityInput) -> LubNullabilityResult? {
        let raw = entry(row.anyMarked, row.anyCapable, row.baseCapable)
        guard raw != .max else { return nil }
        return LubNullabilityResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct NullabilitySubtypeScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_a029d424e5b0ace3") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: NullabilitySubtypeInput) -> NullabilitySubtypeResult? {
        let raw = entry(row.lhs, row.rhs)
        guard raw != .max else { return nil }
        return NullabilitySubtypeResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct ProjectionSubtypeScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_7a4d262cd1d9fdfa") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: ProjectionSubtypeInput) -> ProjectionSubtypeResult? {
        let raw = entry(row.lhs, row.rhs, row.oracleForward, row.oracleBackward)
        guard raw != .max else { return nil }
        return ProjectionSubtypeResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct NominalAlignmentScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_7afc8381eecaab44") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: NominalAlignmentInput) -> NominalAlignmentResult? {
        let raw = entry(row.nullabilityOk, row.sameSymbol, row.reachable)
        guard raw != .max else { return nil }
        return NominalAlignmentResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}
struct SafeMemberCallScalar: Sendable {
    private typealias Entry = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt16
    private let entry: Entry
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_scalar_0d76e5d8c4e6e7a9") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }
    func call(_ row: SafeMemberCallInput) -> SafeMemberCallResult? {
        let raw = entry(row.lateinitForm, row.scopeFunction, row.noArgs, row.constCallee, row.receiverNonNullable)
        guard raw != .max else { return nil }
        return SafeMemberCallResult(tag: UInt8(truncatingIfNeeded: raw))
    }
}

struct LeanScalarBindings: Sendable {
    let captureVariance: CaptureVarianceScalar
    let glbDecision: GlbDecisionScalar
    let lubNullability: LubNullabilityScalar
    let nullabilitySubtype: NullabilitySubtypeScalar
    let projectionSubtype: ProjectionSubtypeScalar
    let nominalAlignment: NominalAlignmentScalar
    let safeMemberCall: SafeMemberCallScalar
    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let captureVariance = CaptureVarianceScalar(resolve: resolve) else { return nil }
        self.captureVariance = captureVariance
        guard let glbDecision = GlbDecisionScalar(resolve: resolve) else { return nil }
        self.glbDecision = glbDecision
        guard let lubNullability = LubNullabilityScalar(resolve: resolve) else { return nil }
        self.lubNullability = lubNullability
        guard let nullabilitySubtype = NullabilitySubtypeScalar(resolve: resolve) else { return nil }
        self.nullabilitySubtype = nullabilitySubtype
        guard let projectionSubtype = ProjectionSubtypeScalar(resolve: resolve) else { return nil }
        self.projectionSubtype = projectionSubtype
        guard let nominalAlignment = NominalAlignmentScalar(resolve: resolve) else { return nil }
        self.nominalAlignment = nominalAlignment
        guard let safeMemberCall = SafeMemberCallScalar(resolve: resolve) else { return nil }
        self.safeMemberCall = safeMemberCall
    }
}
