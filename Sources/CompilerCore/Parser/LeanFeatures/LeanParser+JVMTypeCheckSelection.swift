extension LeanParser {
    enum JVMMutableCollectionSelection: UInt8 {
        case none = 0
        case mutableIterable = 1
        case mutableIterator = 2
        case mutableCollection = 3
        case mutableList = 4
        case mutableSet = 5
        case mutableMap = 6

        init?(kind: String) {
            switch kind {
            case "MutableIterable": self = .mutableIterable
            case "MutableIterator": self = .mutableIterator
            case "MutableCollection": self = .mutableCollection
            case "MutableList": self = .mutableList
            case "MutableSet": self = .mutableSet
            case "MutableMap": self = .mutableMap
            default: return nil
            }
        }
    }

    typealias JVMCastSelectionRoute = LeanJVMTypeCheckSelectionCastRoute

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

    enum JVMInstanceCheckSelectionRoute: UInt8 {
        case runtimeToken = 0
        case inlineReified = 1
        case needReferenceFacts = 2
        case mutableCollectionCheck = 3
        case referenceInstanceOf = 4
        case unsupported = 5
    }

    private static let jvmCastSelectionBinding = JVMCastSelectionScalar(resolve: resolveFeatureSymbol)
    private static let jvmInstanceCheckSelectionBinding = JVMInstanceCheckSelectionScalar(resolve: resolveFeatureSymbol)

    static func jvmCastSelection(_ input: JVMCastSelectionInput) -> (route: JVMCastSelectionRoute, inlineOperation: UInt8) {
        let result = jvmCastSelectionBinding?.call(input)
        let output = requireLeanResult(result)
        return (output.route, output.inlineOperation)
    }

    // Instance checks deliberately use a two-step oracle. Erasing the target
    // type can fail and must not be forced while a runtime-token or
    // inline-reified route wins.
    static func jvmInstanceCheckSelection(_ input: JVMInstanceCheckSelectionInput) -> (route: JVMInstanceCheckSelectionRoute, nullIsInstance: Bool) {
        let result = jvmInstanceCheckSelectionBinding?.call(input)
        let output = requireLeanResult(result)
        guard let route = JVMInstanceCheckSelectionRoute(rawValue: output.route) else {
            preconditionFailure("Lean returned an invalid JVM instance-check selection")
        }
        return (route, output.nullIsInstance != 0)
    }
}
