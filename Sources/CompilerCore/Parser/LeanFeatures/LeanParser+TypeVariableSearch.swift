extension LeanParser {
    private typealias LoadTypeVariableNode = @convention(c) (UnsafeMutableRawPointer, UInt32) -> UInt64
    private typealias ReadTypeVariableChild = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    private typealias TypeVariableSearch = @convention(c) (
        UInt32, UnsafeMutableRawPointer, LoadTypeVariableNode, ReadTypeVariableChild
    ) -> Int32

    private static let typeVariableSearchEntry = featureSymbol(
        "kswiftk_lean_parser_contains_type_variable", as: TypeVariableSearch.self
    )

    enum TypeVariableNode {
        case parameter(isMapped: Bool, isCaptured: Bool)
        case children([TypeID])
    }

    private final class TypeVariableIO {
        let loadNode: (TypeID) -> TypeVariableNode
        var children: [TypeID] = []

        init(loadNode: @escaping (TypeID) -> TypeVariableNode) {
            self.loadNode = loadNode
        }
    }

    static func containsTypeVariable(
        root: TypeID,
        loadNode: @escaping (TypeID) -> TypeVariableNode
    ) -> Bool? {
        guard let search = typeVariableSearchEntry else { return nil }
        let io = TypeVariableIO(loadNode: loadNode)
        let result = withExtendedLifetime(io) {
            search(
                UInt32(bitPattern: root.rawValue), Unmanaged.passUnretained(io).toOpaque(),
                { context, rawID in
                    let io = Unmanaged<TypeVariableIO>.fromOpaque(context).takeUnretainedValue()
                    switch io.loadNode(TypeID(rawValue: Int32(bitPattern: rawID))) {
                    case let .parameter(isMapped, isCaptured):
                        return (isMapped ? 1 : 0) | (isCaptured ? 2 : 0)
                    case let .children(children):
                        io.children = children
                        return UInt64(children.count) << 2
                    }
                },
                { context, index in
                    let io = Unmanaged<TypeVariableIO>.fromOpaque(context).takeUnretainedValue()
                    return UInt32(bitPattern: io.children[index].rawValue)
                }
            )
        }
        switch result {
        case 0: return false
        case 1: return true
        default: return nil
        }
    }
}
