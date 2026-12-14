extension LeanParser {
    typealias JVMCastSelectionRoute = LeanJVMTypeCheckSelectionCastRoute
    typealias JVMInstanceCheckSelectionRoute = LeanJVMTypeCheckSelectionInstanceCheckRoute

    static func jvmMutableCollectionKind(_ kind: String) -> LeanJVMTypeCheckSelectionMutableCollectionKind? {
        switch kind {
        case "MutableIterable": .mutableIterable
        case "MutableIterator": .mutableIterator
        case "MutableCollection": .mutableCollection
        case "MutableList": .mutableList
        case "MutableSet": .mutableSet
        case "MutableMap": .mutableMap
        default: nil
        }
    }

    private static let jvmCastSelectionBinding = JVMCastSelectionScalar(resolve: resolveFeatureSymbol)
    private static let jvmInstanceCheckSelectionBinding = JVMInstanceCheckSelectionScalar(resolve: resolveFeatureSymbol)

    static func jvmCastSelection(_ input: JVMCastSelectionInput) -> (route: JVMCastSelectionRoute, inlineOperation: UInt8) {
        let result = jvmCastSelectionBinding?.call(input)
        let output = requireLeanResult(result)
        return (output.route, output.inlineOperation)
    }

    static func jvmInstanceCheckSelection(_ input: JVMInstanceCheckSelectionInput) -> (route: JVMInstanceCheckSelectionRoute, nullIsInstance: Bool) {
        let result = jvmInstanceCheckSelectionBinding?.call(input)
        let output = requireLeanResult(result)
        return (output.route, output.nullIsInstance)
    }
}
