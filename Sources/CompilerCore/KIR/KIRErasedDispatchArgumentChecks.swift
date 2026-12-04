private func encodeUInt32LE(_ value: UInt32, into bytes: inout [UInt8]) {
    bytes.append(UInt8(value & 0xff))
    bytes.append(UInt8((value >> 8) & 0xff))
    bytes.append(UInt8((value >> 16) & 0xff))
    bytes.append(UInt8((value >> 24) & 0xff))
}

private func erasedBridgeTypeNodes(start: TypeID, sema: SemaModule) -> (bytes: [UInt8], count: Int)? {
    var pending = [start]
    var emitted: Set<TypeID> = []
    var nodes: [(type: TypeID, isTypeParam: Bool, nullable: Bool, symbol: SymbolID?, bound: TypeID?)] = []
    var index = 0
    while index < pending.count {
        let type = pending[index]
        index += 1
        guard emitted.insert(type).inserted else { continue }
        if case let .typeParam(parameter) = sema.types.kind(of: type) {
            let bound = sema.symbols.typeParameterUpperBound(for: parameter.symbol)
            nodes.append((type, true, sema.types.nullability(of: type) == .nullable, parameter.symbol, bound))
            if let bound, !emitted.contains(bound) { pending.append(bound) }
        } else {
            nodes.append((type, false, sema.types.nullability(of: type) == .nullable, nil, nil))
        }
        guard nodes.count < 100_000 else { return nil }
    }

    var bytes: [UInt8] = []
    bytes.reserveCapacity(nodes.count * 16)
    for node in nodes {
        encodeUInt32LE(UInt32(bitPattern: node.type.rawValue), into: &bytes)
        bytes.append(node.isTypeParam ? 1 : 0)
        bytes.append(node.nullable ? 1 : 0)
        bytes.append(node.bound == nil ? 0 : 1)
        bytes.append(0)
        encodeUInt32LE(UInt32(bitPattern: node.symbol?.rawValue ?? 0), into: &bytes)
        encodeUInt32LE(UInt32(bitPattern: node.bound?.rawValue ?? 0), into: &bytes)
    }
    return (bytes, nodes.count)
}

func kirErasedDispatchArgumentCastTarget(
    implementationType: TypeID,
    dispatchType: TypeID,
    sema: SemaModule,
    allowNonTypeParameterDispatchType: Bool = false
) -> TypeID? {
    if !allowNonTypeParameterDispatchType {
        guard case .typeParam = sema.types.kind(of: dispatchType) else {
            return nil
        }
    }

    func erasedUpperBound(_ type: TypeID) -> TypeID {
        var current = kirDefinitelyNotNullTypeParameter(of: type, sema: sema) ?? type
        var visited: Set<SymbolID> = []
        while case let .typeParam(parameter) = sema.types.kind(of: current) {
            guard visited.insert(parameter.symbol).inserted,
                  let bound = sema.symbols.typeParameterUpperBound(for: parameter.symbol)
            else {
                return sema.types.nullableAnyType
            }
            current = bound
        }
        return current
    }

    let target = erasedUpperBound(implementationType)
    let targetIsPrimitive: Bool
    switch sema.types.kind(of: target) {
    case .classType, .stringStruct, .functionType, .kClassType:
        targetIsPrimitive = false
    case .nothing:
        targetIsPrimitive = false
    case .primitive:
        // KUU-3172: the unboxing bridge alone is not enough for primitive
        // parameters — `kk_unbox_int` & friends pass a wrong-type object
        // through unchanged, so `Base<T>.foo(x: T)` overridden as
        // `foo(x: Int)` silently forwarded any reference argument where
        // the JVM bridge's `checkcast Integer` throws ClassCastException.
        targetIsPrimitive = true
    default:
        return nil
    }
    // A bridge checkcast checks the classifier and accepts null independently
    // of the implementation's non-null contract, preserving nullable bounds —
    // except for primitive targets, whose unboxed representation cannot carry
    // the null sentinel: a null slipping through the cast would unbox to a
    // bogus value rather than reach code that still observes it as null.
    // Honoring the parameter's null contract there matches the JVM bridge's
    // unbox call, which NPEs on a null argument (KUU-3172).
    let nullableTarget = targetIsPrimitive
        && !kirErasedDispatchImplementationAcceptsNull(implementationType, sema: sema)
        ? sema.types.withNullability(.nonNull, for: target)
        : sema.types.withNullability(.nullable, for: target)
    let dispatchBound = sema.types.withNullability(.nullable, for: erasedUpperBound(dispatchType))
    guard !sema.types.isSubtype(dispatchBound, nullableTarget) else {
        return nil
    }
    return nullableTarget
}

func kirErasedDispatchImplementationAcceptsNull(
    _ implementationType: TypeID,
    sema: SemaModule
) -> Bool {
    if let graph = erasedBridgeTypeNodes(start: implementationType, sema: sema),
       let result = LeanParser.erasedBridgeCheck(
           bytes: graph.bytes,
           nodeCount: graph.count,
           startRaw: UInt32(bitPattern: implementationType.rawValue),
           acceptsNullMode: true
       ) {
        return result.acceptsNull
    }
    return kirErasedDispatchImplementationAcceptsNullLegacy(implementationType, sema: sema)
}

private func kirErasedDispatchImplementationAcceptsNullLegacy(
    _ implementationType: TypeID,
    sema: SemaModule
) -> Bool {
    var current = implementationType
    var visited: Set<SymbolID> = []
    while case let .typeParam(parameter) = sema.types.kind(of: current) {
        if sema.types.nullability(of: current) == .nullable {
            return true
        }
        guard visited.insert(parameter.symbol).inserted,
              let bound = sema.symbols.typeParameterUpperBound(for: parameter.symbol)
        else {
            return true
        }
        current = bound
    }
    return sema.types.nullability(of: current) == .nullable
}

enum KIRSpecialBuiltinBarrierDefault {
    case booleanFalse
    case indexNegativeOne
    case nullValue
}

func kirSpecialBuiltinBarrierDefault(
    for interfaceMethod: SymbolID,
    sema: SemaModule,
    interner: StringInterner
) -> KIRSpecialBuiltinBarrierDefault? {
    guard let method = sema.symbols.symbol(interfaceMethod),
          method.kind == .function,
          method.fqName.count == 4,
          interner.resolve(method.fqName[0]) == "kotlin",
          interner.resolve(method.fqName[1]) == "collections",
          sema.symbols.functionSignature(for: interfaceMethod)?.parameterTypes.count == 1
    else {
        return nil
    }
    let owner = interner.resolve(method.fqName[2])
    let name = interner.resolve(method.fqName[3])
    switch (owner, name) {
    case ("Collection", "contains"), ("Collection", "containsAll"),
         ("Set", "contains"),
         ("MutableCollection", "remove"), ("MutableCollection", "removeAll"), ("MutableCollection", "retainAll"),
         ("MutableSet", "remove"), ("MutableSet", "removeAll"), ("MutableSet", "retainAll"),
         ("MutableList", "remove"), ("MutableList", "removeAll"), ("MutableList", "retainAll"),
         ("Map", "containsKey"), ("Map", "containsValue"):
        return .booleanFalse
    case ("List", "indexOf"), ("List", "lastIndexOf"):
        return .indexNegativeOne
    case ("Map", "get"), ("MutableMap", "remove"):
        return .nullValue
    default:
        return nil
    }
}

func kirErasedDispatchBarrierCheckType(
    implementationParamType: TypeID,
    sema: SemaModule
) -> TypeID? {
    guard sema.types.kind(of: implementationParamType) != .error else {
        return nil
    }
    if let graph = erasedBridgeTypeNodes(start: implementationParamType, sema: sema),
       let result = LeanParser.erasedBridgeCheck(
           bytes: graph.bytes,
           nodeCount: graph.count,
           startRaw: UInt32(bitPattern: implementationParamType.rawValue),
           acceptsNullMode: false
       ) {
        guard let raw = result.checkTypeRaw else { return nil }
        return TypeID(rawValue: Int32(bitPattern: raw))
    }
    return kirErasedDispatchBarrierCheckTypeLegacy(implementationParamType: implementationParamType, sema: sema)
}

private func kirErasedDispatchBarrierCheckTypeLegacy(
    implementationParamType: TypeID,
    sema: SemaModule
) -> TypeID? {
    var current = implementationParamType
    var visited: Set<SymbolID> = []
    while case let .typeParam(parameter) = sema.types.kind(of: current) {
        guard visited.insert(parameter.symbol).inserted,
              let bound = sema.symbols.typeParameterUpperBound(for: parameter.symbol)
        else {
            return nil
        }
        current = bound
    }
    guard sema.types.nullability(of: current) != .nullable else {
        return nil
    }
    return current
}
