typealias WhenConditionKey = [UInt64]

func whenConditionKey(
    for condition: ExprID,
    subject: ExprID?,
    ast: ASTModule,
    sema: SemaModule
) -> WhenConditionKey? {
    var words: [UInt64] = []
    appendWhenConditionFacts(for: condition, subject: subject, ast: ast, sema: sema, to: &words)
    let key = LeanParser.whenConditionKey(words: words)
    return key.isEmpty ? nil : key
}

func deduplicateWhenConditions(
    _ conditions: [ExprID],
    subject: ExprID?,
    ast: ASTModule,
    sema: SemaModule
) -> [ExprID] {
    var words: [UInt64] = []
    words.reserveCapacity(conditions.count * 4)
    for condition in conditions {
        appendWhenConditionFacts(for: condition, subject: subject, ast: ast, sema: sema, to: &words)
    }
    let keep = LeanParser.whenConditionKeepMask(
        words: words, equalityKind: whenSubjectEqualityKind(subject, sema: sema).rawValue
    )
    precondition(keep.count == conditions.count)
    return zip(conditions, keep).compactMap { condition, keep in keep == 1 ? condition : nil }
}

private enum WhenSubjectEqualityKind: UInt64 {
    case subjectless = 0, primitive, string, enumType, other
}

private func whenSubjectEqualityKind(_ subject: ExprID?, sema: SemaModule) -> WhenSubjectEqualityKind {
    guard let subject else { return .subjectless }
    guard let type = sema.bindings.exprType(for: subject) else { return .other }
    switch sema.types.kind(of: type) {
    case .primitive: return .primitive
    case .stringStruct: return .string
    case let .classType(info):
        return sema.symbols.symbol(info.classSymbol)?.kind == .enumClass ? .enumType : .other
    default: return .other
    }
}

private struct WhenConditionFact {
    enum Kind: UInt64 {
        case null = 1, int, long, uint, ulong, double, float, char, bool, string, name, member, typeTest, unknown
    }

    let kind: Kind
    let value: UInt64
    let flags: UInt64

    init(_ kind: Kind, _ value: UInt64 = 0, flags: UInt64 = 0) {
        self.kind = kind
        self.value = value
        self.flags = flags
    }
}

private func appendWhenConditionFacts(
    for condition: ExprID,
    subject: ExprID?,
    ast: ASTModule,
    sema: SemaModule,
    to words: inout [UInt64]
) {
    var chain: [WhenConditionFact] = []
    var current = condition
    while let expr = ast.arena.expr(current),
          case let .memberCall(receiver, _, _, args, _) = expr,
          !sema.bindings.isFQNQualifiedValueExpr(current)
    {
        let isCall = !args.isEmpty || ast.arena.isExplicitCall(current)
        chain.append(whenConditionSymbolFact(
            .member, for: current, isCall: isCall, sema: sema
        ))
        current = receiver
    }

    let leaf: WhenConditionFact = switch ast.arena.expr(current) {
    case .nullLiteral: .init(.null)
    case let .intLiteral(value, _): .init(.int, UInt64(bitPattern: value))
    case let .longLiteral(value, _): .init(.long, UInt64(bitPattern: value))
    case let .uintLiteral(value, _): .init(.uint, value)
    case let .ulongLiteral(value, _): .init(.ulong, value)
    case let .doubleLiteral(value, _): .init(.double, value.bitPattern)
    case let .floatLiteral(value, _): .init(.float, value.bitPattern)
    case let .charLiteral(value, _): .init(.char, UInt64(value))
    case let .boolLiteral(value, _): .init(.bool, value ? 1 : 0)
    case let .stringLiteral(value, _): .init(.string, UInt64(UInt32(bitPattern: value.rawValue)))
    case .nameRef, .memberCall:
        whenConditionSymbolFact(.name, for: current, sema: sema)
    case let .isCheck(operand, _, negated, _):
        whenConditionTypeTestFact(for: current, operand: operand, subject: subject, negated: negated, sema: sema)
    default: .init(.unknown)
    }

    // ABI: receiver first, then member nodes. Each node is (kind, value, flags), with 0 ending a condition.
    words.append(contentsOf: [leaf.kind.rawValue, leaf.value, leaf.flags])
    for member in chain.reversed() {
        words.append(contentsOf: [member.kind.rawValue, member.value, member.flags])
    }
    words.append(0)
}

private func whenConditionTypeTestFact(
    for expr: ExprID, operand: ExprID, subject: ExprID?, negated: Bool, sema: SemaModule
) -> WhenConditionFact {
    let target = sema.bindings.isCheckTargetType(for: expr)
    let resolved = target.map { $0 != sema.types.errorType } ?? false
    let flags: UInt64 = (resolved ? 1 : 0) | (negated ? 2 : 0) | (operand == subject ? 4 : 0)
    return .init(.typeTest, UInt64(UInt32(bitPattern: target?.rawValue ?? 0)), flags: flags)
}

private func whenConditionSymbolFact(
    _ kind: WhenConditionFact.Kind,
    for expr: ExprID,
    isCall: Bool = false,
    sema: SemaModule
) -> WhenConditionFact {
    let symbols = sema.symbols
    guard let id = sema.bindings.identifierSymbols[expr], let symbol = symbols.symbol(id) else {
        return .init(.unknown)
    }
    let symbolKind: UInt64 = switch symbol.kind {
    case .package, .class, .interface, .object, .enumClass, .annotationClass, .typeAlias: 1
    case .local, .valueParameter: 2
    case .property: 3
    case .field: 4
    default: 0
    }

    let isEnumEntry = symbol.kind == .field
        && symbols.lookupAll(fqName: Array(symbol.fqName.dropLast())).contains {
            symbols.symbol($0)?.kind == .enumClass
        }
    let hasDelegate = symbols.delegateStorageSymbol(for: id) != nil
        || symbols.delegateGetValueSymbol(for: id) != nil
    let hasExtensionReceiver = symbols.hasExtensionPropertyReceiver(id)

    // ABI: bits 0–2 store the symbol kind. Each remaining bit records one access fact.
    var flags = symbolKind
    flags |= (symbol.flags.contains(.constValue) ? 0x0008 : 0)
    flags |= (isEnumEntry ? 0x0010 : 0)
    flags |= (symbol.flags.contains(.mutable) ? 0x0020 : 0)
    flags |= (symbol.flags.contains(.lateinitProperty) ? 0x0040 : 0)
    flags |= (symbol.flags.contains(.openType) ? 0x0080 : 0)
    flags |= (symbol.flags.contains(.abstractType) ? 0x0100 : 0)
    flags |= (symbol.flags.contains(.importedLibrary) ? 0x0200 : 0)
    flags |= (symbol.flags.contains(.overrideMember) ? 0x0400 : 0)
    flags |= (symbol.flags.contains(.finalMember) ? 0x0800 : 0)
    flags |= (symbols.propertyHasCustomGetter(for: id) ? 0x1000 : 0)
    flags |= (hasDelegate ? 0x2000 : 0)
    flags |= (hasExtensionReceiver ? 0x4000 : 0)
    flags |= (isCall ? 0x8000 : 0)
    return .init(kind, UInt64(UInt32(bitPattern: id.rawValue)), flags: flags)
}
