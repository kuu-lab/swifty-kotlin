extension LeanParser {
    enum NestedCallTypeTag: UInt8 {
        case nothing = 1
        case error = 2
    }

    private typealias ReadTypeNode = @convention(c) (UnsafeRawPointer, UInt32) -> UInt64
    private typealias ReadTypeChild = @convention(c) (UnsafeRawPointer, UInt32, Int) -> UInt64
    private typealias ScanNestedCallType = @convention(c) (
        UnsafeRawPointer, UInt32, UInt8, UInt64, ReadTypeNode, ReadTypeChild
    ) -> UInt8

    private static let nestedCallTypeContainmentEntry = featureSymbol(
        "kswiftk_lean_parser_nested_call_type_contains", as: ScanNestedCallType.self
    )

    static func nestedCallTypeContains(_ target: NestedCallTypeTag, in root: TypeID, types: TypeSystem, depth: Int) -> Bool {
        guard let scan = nestedCallTypeContainmentEntry else {
            preconditionFailure("Lean nested-call type containment is unavailable")
        }
        let result = withUnsafePointer(to: types) { context in
            scan(
                context, UInt32(bitPattern: root.rawValue), target.rawValue, UInt64(bitPattern: Int64(depth)),
                { context, rawType in
                    let types = context.assumingMemoryBound(to: TypeSystem.self).pointee
                    return LeanParser.nestedCallTypeNode(TypeID(rawValue: Int32(bitPattern: rawType)), types: types)
                },
                { context, rawType, index in
                    let types = context.assumingMemoryBound(to: TypeSystem.self).pointee
                    let type = TypeID(rawValue: Int32(bitPattern: rawType))
                    guard let child = LeanParser.nestedCallTypeChild(type, at: index, types: types) else {
                        return UInt64.max
                    }
                    return UInt64(UInt32(bitPattern: child.rawValue))
                }
            )
        }
        switch result {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Lean nested-call type containment failed")
        }
    }

    private static func nestedCallTypeNode(_ type: TypeID, types: TypeSystem) -> UInt64 {
        if type == types.errorType {
            return UInt64(NestedCallTypeTag.error.rawValue)
        }
        // The low two bits encode the tag and the remaining bits encode the number of child slots.
        switch types.kind(of: type) {
        case .nothing:
            return UInt64(NestedCallTypeTag.nothing.rawValue)
        case let .classType(classType):
            return UInt64(classType.args.count) << 2
        case let .intersection(parts):
            return UInt64(parts.count) << 2
        case let .functionType(functionType):
            return UInt64(functionType.params.count + 1) << 2
        default:
            return 0
        }
    }

    private static func nestedCallTypeChild(_ type: TypeID, at index: Int, types: TypeSystem) -> TypeID? {
        switch types.kind(of: type) {
        case let .classType(classType):
            switch classType.args[index] {
            case let .invariant(inner), let .out(inner), let .in(inner): return inner
            case .star: return nil
            }
        case let .intersection(parts):
            return parts[index]
        case let .functionType(functionType):
            return index == functionType.params.count ? functionType.returnType : functionType.params[index]
        default:
            preconditionFailure("Lean requested a child of a leaf type")
        }
    }
}
