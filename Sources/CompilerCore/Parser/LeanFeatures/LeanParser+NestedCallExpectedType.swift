extension LeanParser {
    private enum NestedCallExpectedTypeOperation: UInt8 {
        case refinement = 0
        case concrete = 1
    }

    enum ConcreteNestedCallExpectedTypePlan: Equatable {
        case noCandidate
        case original([TypeArg])
        case linkedHashMap([TypeArg])
        case unavailable
    }

    private struct NestedCallExpectedTypeState {
        let types: TypeSystem
        let isLinkedHashMapConstructor: () -> Bool
        var arguments: [TypeArg] = []
    }

    private typealias ReadNestedCallShape = @convention(c) (UnsafeRawPointer, UInt32) -> UInt64
    private typealias ReadNestedCallArgument = @convention(c) (UnsafeRawPointer, UInt32, Int) -> UInt64
    private typealias CheckNestedCallLinkedHashMap = @convention(c) (UnsafeRawPointer) -> UInt8
    private typealias EmitNestedCallArgument = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void
    private typealias PlanNestedCallExpectedType = @convention(c) (
        UInt8, UInt32, UInt32, UnsafeMutableRawPointer, ReadNestedCallShape, ReadNestedCallArgument,
        CheckNestedCallLinkedHashMap, EmitNestedCallArgument
    ) -> UInt64

    private static let nestedCallExpectedTypeEntry = featureSymbol(
        "kswiftk_lean_parser_nested_call_expected_type", as: PlanNestedCallExpectedType.self
    )

    private static let readNestedCallShape: ReadNestedCallShape = { rawState, rawType in
        let types = rawState.assumingMemoryBound(to: NestedCallExpectedTypeState.self).pointee.types
        let type = TypeID(rawValue: Int32(bitPattern: rawType))
        if type == types.anyType { return 1 << 32 }
        if type == types.nullableAnyType { return 2 << 32 }
        guard case let .classType(nominal) = types.kind(of: type) else { return 0 }
        return ((UInt64(nominal.args.count) + 3) << 32) | UInt64(UInt32(bitPattern: nominal.classSymbol.rawValue))
    }

    private static let readNestedCallArgument: ReadNestedCallArgument = { rawState, rawType, index in
        let types = rawState.assumingMemoryBound(to: NestedCallExpectedTypeState.self).pointee.types
        let type = TypeID(rawValue: Int32(bitPattern: rawType))
        guard case let .classType(nominal) = types.kind(of: type) else {
            preconditionFailure("Lean requested a nested call type argument from a non-nominal type")
        }
        switch nominal.args[index] {
        case .star: return 0
        case let .invariant(inner): return (1 << 32) | UInt64(UInt32(bitPattern: inner.rawValue))
        case let .out(inner): return (2 << 32) | UInt64(UInt32(bitPattern: inner.rawValue))
        case let .in(inner): return (3 << 32) | UInt64(UInt32(bitPattern: inner.rawValue))
        }
    }

    private static let checkNestedCallLinkedHashMap: CheckNestedCallLinkedHashMap = { rawState in
        rawState.assumingMemoryBound(to: NestedCallExpectedTypeState.self).pointee.isLinkedHashMapConstructor() ? 1 : 0
    }

    private static let emitNestedCallArgument: EmitNestedCallArgument = { rawState, rawType in
        let state = rawState.assumingMemoryBound(to: NestedCallExpectedTypeState.self)
        state.pointee.arguments.append(.invariant(TypeID(rawValue: Int32(bitPattern: rawType))))
    }

    static func nestedCallRefinesAnyArgument(inferred: TypeID, expected: TypeID, types: TypeSystem) -> Bool? {
        switch runNestedCallExpectedType(.refinement, original: inferred, expected: expected, types: types).code {
        case 0: return false
        case 1: return true
        default: return nil
        }
    }

    static func concreteNestedCallExpectedTypePlan(
        original: TypeID,
        bound: TypeID,
        types: TypeSystem,
        isLinkedHashMapConstructor: () -> Bool
    ) -> ConcreteNestedCallExpectedTypePlan {
        let result = runNestedCallExpectedType(
            .concrete, original: original, expected: bound, types: types,
            isLinkedHashMapConstructor: isLinkedHashMapConstructor
        )
        switch result.code {
        case 0: return .noCandidate
        case 1: return .original(result.arguments)
        case 2: return .linkedHashMap(result.arguments)
        default: return .unavailable
        }
    }

    private static func runNestedCallExpectedType(
        _ operation: NestedCallExpectedTypeOperation,
        original: TypeID,
        expected: TypeID,
        types: TypeSystem,
        isLinkedHashMapConstructor: () -> Bool = { false }
    ) -> (code: UInt64, arguments: [TypeArg]) {
        guard let plan = nestedCallExpectedTypeEntry else { return (UInt64.max, []) }
        return withoutActuallyEscaping(isLinkedHashMapConstructor) { isLinkedHashMapConstructor in
            var state = NestedCallExpectedTypeState(types: types, isLinkedHashMapConstructor: isLinkedHashMapConstructor)
            let code = withUnsafeMutablePointer(to: &state) { pointer in
                plan(
                    operation.rawValue, UInt32(bitPattern: original.rawValue), UInt32(bitPattern: expected.rawValue),
                    pointer, readNestedCallShape, readNestedCallArgument, checkNestedCallLinkedHashMap,
                    emitNestedCallArgument
                )
            }
            return (code, state.arguments)
        }
    }
}
