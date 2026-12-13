import Foundation

extension LeanParser {
    static func specialBuiltinBarrierDefault(owner: String, name: String, arity: Int) -> KIRSpecialBuiltinBarrierDefault? {
        var bytes = Array(owner.precomposedStringWithCanonicalMapping.utf8)
        let ownerByteCount = bytes.count
        bytes.append(contentsOf: name.precomposedStringWithCanonicalMapping.utf8)
        let result = requireLeanResult(runScan(SpecialBuiltinBarrierDefaultInput(
            bytes: bytes,
            ownerByteCount: UInt64(ownerByteCount),
            arity: UInt64(arity)
        )))
        switch result.tag {
        case 0: return nil
        case 1: return .booleanFalse
        case 2: return .indexNegativeOne
        case 3: return .nullValue
        default: preconditionFailure("Lean returned an invalid special builtin barrier default")
        }
    }
}
