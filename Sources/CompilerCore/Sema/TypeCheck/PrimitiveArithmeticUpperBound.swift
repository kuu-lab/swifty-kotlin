func resolvePrimitiveArithmeticUpperBound(
    of type: TypeID,
    types: TypeSystem,
    symbols: SymbolTable
) -> TypeID? {
    resolvePrimitiveUpperBound(of: type, arithmetic: true, types: types, symbols: symbols)
}

func resolvePrimitiveValueUpperBound(
    of type: TypeID,
    types: TypeSystem,
    symbols: SymbolTable
) -> TypeID? {
    resolvePrimitiveUpperBound(of: type, arithmetic: false, types: types, symbols: symbols)
}

private enum PrimitiveUpperBoundNodeTag: UInt64 {
    case other = 0
    case nonNullAny = 1
    case primitive = 2
    case intersection = 3
    case capture = 4
    case parameter = 5
}

private enum PrimitiveUpperBoundNullability: UInt8 {
    case nonNull = 0
    case nullable = 1
    case platform = 2

    init(_ nullability: Nullability) {
        switch nullability {
        case .nonNull: self = .nonNull
        case .nullable: self = .nullable
        case .platformType: self = .platform
        }
    }

    var typeNullability: Nullability {
        switch self {
        case .nonNull: .nonNull
        case .nullable: .nullable
        case .platform: .platformType
        }
    }
}

private func resolvePrimitiveUpperBound(
    of root: TypeID,
    arithmetic: Bool,
    types: TypeSystem,
    symbols: SymbolTable
) -> TypeID? {
    var nodes = [root]
    var indices: [TypeID: UInt64] = [root: 0]
    var words: [UInt64] = [0]
    var cursor = 0

    func index(of type: TypeID) -> UInt64 {
        if let existing = indices[type] { return existing }
        let index = UInt64(nodes.count)
        indices[type] = index
        nodes.append(type)
        return index
    }

    func appendChildren(_ children: [TypeID]) {
        words.append(UInt64(children.count))
        for child in children {
            words.append(index(of: child))
        }
    }

    while cursor < nodes.count {
        let type = nodes[cursor]
        cursor += 1
        switch types.kind(of: type) {
        case .any(.nonNull):
            words.append(PrimitiveUpperBoundNodeTag.nonNullAny.rawValue)
        case let .primitive(_, nullability):
            words.append(PrimitiveUpperBoundNodeTag.primitive.rawValue)
            words.append(UInt64(types.makeNonNullable(type).rawValue))
            words.append(UInt64(PrimitiveUpperBoundNullability(nullability).rawValue))
        case let .intersection(parts):
            words.append(PrimitiveUpperBoundNodeTag.intersection.rawValue)
            appendChildren(parts)
        case let .typeParam(parameter):
            let nullability = UInt64(PrimitiveUpperBoundNullability(parameter.nullability).rawValue)
            if let capture = parameter.capture {
                words.append(PrimitiveUpperBoundNodeTag.capture.rawValue)
                words.append(nullability)
                words.append(index(of: capture.upper))
            } else {
                words.append(PrimitiveUpperBoundNodeTag.parameter.rawValue)
                words.append(nullability)
                words.append(UInt64(UInt32(bitPattern: parameter.symbol.rawValue)))
                appendChildren(symbols.typeParameterUpperBounds(for: parameter.symbol))
            }
        default:
            words.append(PrimitiveUpperBoundNodeTag.other.rawValue)
        }
    }
    words[0] = UInt64(nodes.count)

    let result = requireLeanResult(LeanParser.runScan(PrimitiveUpperBoundInput(
        words: words,
        arithmetic: arithmetic ? 1 : 0
    )))
    if result.status == 1 { return nil }
    guard result.status == 2,
          let identity = Int32(exactly: result.identity),
          let nullability = PrimitiveUpperBoundNullability(rawValue: result.nullability),
          case let .primitive(primitive, .nonNull) = types.kind(of: TypeID(rawValue: identity))
    else {
        preconditionFailure("Invalid primitive upper-bound result from Lean.")
    }
    return types.make(.primitive(primitive, nullability.typeNullability))
}
