private func encodeUInt32LE(_ value: UInt32, into bytes: inout [UInt8]) {
    bytes.append(UInt8(value & 0xff))
    bytes.append(UInt8((value >> 8) & 0xff))
    bytes.append(UInt8((value >> 16) & 0xff))
    bytes.append(UInt8((value >> 24) & 0xff))
}

private func erasedBridgeTypeNodes(starts: [TypeID], sema: SemaModule) -> (bytes: [UInt8], count: Int) {
    var bytes: [UInt8] = []
    var seen: Set<TypeID> = []
    for start in starts {
        var next: TypeID? = start
        while let type = next, seen.insert(type).inserted {
            let kind: UInt8
            var parameter: SymbolID? = nil
            next = nil
            switch sema.types.kind(of: type) {
            case let .typeParam(typeParameter):
                kind = 1
                parameter = typeParameter.symbol
                next = sema.symbols.typeParameterUpperBound(for: typeParameter.symbol)
            case .primitive: kind = 2
            case .classType: kind = 3
            case .stringStruct: kind = 4
            case .functionType: kind = 5
            case .kClassType: kind = 6
            case .nothing: kind = 7
            default: kind = 0
            }

            encodeUInt32LE(UInt32(bitPattern: type.rawValue), into: &bytes)
            bytes.append(kind)
            bytes.append(sema.types.nullability(of: type) == .nullable ? 1 : 0)
            bytes.append(next == nil ? 0 : 1)
            bytes.append(0)
            encodeUInt32LE(UInt32(bitPattern: parameter?.rawValue ?? 0), into: &bytes)
            encodeUInt32LE(UInt32(bitPattern: next?.rawValue ?? 0), into: &bytes)
        }
    }
    return (bytes, seen.count)
}

func kirErasedDispatchArgumentCastTarget(
    implementationType: TypeID,
    dispatchType: TypeID,
    sema: SemaModule,
    allowNonTypeParameterDispatchType: Bool = false
) -> TypeID? {
    // Erasure unwraps T & Any, but the primitive nullability check uses the original implementation type.
    let implementationStart = kirDefinitelyNotNullTypeParameter(of: implementationType, sema: sema) ?? implementationType
    let dispatchStart = kirDefinitelyNotNullTypeParameter(of: dispatchType, sema: sema) ?? dispatchType
    let graph = erasedBridgeTypeNodes(
        starts: [implementationType, dispatchType, implementationStart, dispatchStart],
        sema: sema
    )
    guard let plan = LeanParser.erasedBridgeCastPlan(ErasedBridgeCastPlanInput(
        bytes: graph.bytes,
        nodeCount: UInt64(graph.count),
        implementationRaw: UInt64(UInt32(bitPattern: implementationType.rawValue)),
        dispatchRaw: UInt64(UInt32(bitPattern: dispatchType.rawValue)),
        implementationStartRaw: UInt64(UInt32(bitPattern: implementationStart.rawValue)),
        dispatchStartRaw: UInt64(UInt32(bitPattern: dispatchStart.rawValue)),
        nullableAnyRaw: UInt64(UInt32(bitPattern: sema.types.nullableAnyType.rawValue)),
        allowNonTypeParameterDispatch: allowNonTypeParameterDispatchType
    )) else {
        return nil
    }

    let target = sema.types.withNullability(plan.targetNullable ? .nullable : .nonNull, for: plan.target)
    let dispatchBound = sema.types.withNullability(.nullable, for: plan.dispatchBound)
    let dispatchIsSubtype = sema.types.isSubtype(dispatchBound, target)
    return LeanParser.erasedBridgeNeedsCast(dispatchIsSubtype: dispatchIsSubtype) ? target : nil
}

func kirErasedDispatchImplementationAcceptsNull(
    _ implementationType: TypeID,
    sema: SemaModule
) -> Bool {
    let graph = erasedBridgeTypeNodes(starts: [implementationType], sema: sema)
    if let result = LeanParser.erasedBridgeCheck(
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
    let graph = erasedBridgeTypeNodes(starts: [implementationParamType], sema: sema)
    if let result = LeanParser.erasedBridgeCheck(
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
