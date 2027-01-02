/// Portable physical getter result shared by JVM catalog projection and
/// member lowering. Source eligibility and loaded-method selection remain
/// in their respective consumers.
package enum JVMRangeGetterABI {
    package static func portableResult(owner: String, property: String) -> JVMValueType? {
        guard ["start", "endInclusive", "endExclusive"].contains(property) else { return nil }
        let boxedType: String
        switch owner {
        case "kotlin/ranges/IntRange": boxedType = "java/lang/Integer"
        case "kotlin/ranges/LongRange": boxedType = "java/lang/Long"
        case "kotlin/ranges/CharRange": boxedType = "java/lang/Character"
        default: return nil
        }
        return .reference(boxedType, nullable: false)
    }
}
