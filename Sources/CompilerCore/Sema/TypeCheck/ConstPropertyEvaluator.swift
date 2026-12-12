package final class ConstPropertyEvaluator {
    private let ast: ASTModule
    private let sema: SemaModule
    private let interner: StringInterner
    private var properties: [SymbolID: PropertyDecl] = [:]
    private var collected: Set<DeclID> = []
    private var evaluating: Set<SymbolID> = []
    private var evaluated: Set<SymbolID> = []
    private var failed: Set<SymbolID> = []

    init(ast: ASTModule, sema: SemaModule, interner: StringInterner) {
        self.ast = ast
        self.sema = sema
        self.interner = interner
        for declID in ast.activeDeclarationIDs.sorted(by: { $0.rawValue < $1.rawValue }) {
            collectProperties(in: declID)
        }
    }

    private func collectProperties(in declID: DeclID) {
        guard collected.insert(declID).inserted else { return }
        switch ast.arena.decl(declID) {
        case let .propertyDecl(property):
            guard property.modifiers.contains(.const),
                  let symbol = sema.bindings.declSymbol(for: declID)
            else { return }
            properties[symbol] = property
        case let .classDecl(decl):
            for child in decl.memberProperties + decl.nestedClasses + decl.nestedObjects {
                collectProperties(in: child)
            }
            if let companion = decl.companionObject { collectProperties(in: companion) }
        case let .interfaceDecl(decl):
            for child in decl.memberProperties + decl.nestedClasses + decl.nestedObjects {
                collectProperties(in: child)
            }
            if let companion = decl.companionObject { collectProperties(in: companion) }
        case let .objectDecl(decl):
            for child in decl.memberProperties + decl.nestedClasses + decl.nestedObjects {
                collectProperties(in: child)
            }
        default:
            break
        }
    }

    func evaluate(diagnostics: DiagnosticEngine) {
        for symbol in properties.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let property = properties[symbol], property.initializer != nil else { continue }
            if constant(for: symbol) == nil {
                diagnostics.error(
                    "KSWIFTK-SEMA-0083",
                    "'const val' initializer must be a compile-time constant expression.",
                    range: property.range
                )
            }
        }
    }

    func constantExpression(_ expression: ExprID) -> KIRExprKind? {
        let collector = ConstantCollector(
            resolvedConstant: { [self] expr in resolvedConstant(for: expr) },
            canFoldMemberCall: { [self] expr in
                LeanParser.canFoldConstMemberCall(expr, ast: ast, sema: sema, interner: interner)
            }
        )
        if let value = collector.literalConstantExpr(expression, ast: ast, interner: interner) { return value }
        if sema.bindings.exprType(for: expression) == sema.types.stringType,
           let text = collector.constantStringConcatOperandText(expression, ast: ast, sema: sema, interner: interner) {
            return .stringLiteral(interner.intern(text))
        }
        return nil
    }

    private func constant(for symbol: SymbolID) -> KIRExprKind? {
        if properties[symbol] == nil || evaluated.contains(symbol),
           let value = sema.symbols.constValueExprKind(for: symbol) { return value }
        if let value = Self.primitiveCompanionConstant(
            for: symbol, symbols: sema.symbols, types: sema.types, interner: interner
        ) { return value }
        guard !failed.contains(symbol), evaluating.count < DataFlowSemaPhase.maxStructuralRecursionDepth,
              let property = properties[symbol], !property.isVar,
              let initializer = property.initializer,
              evaluating.insert(symbol).inserted
        else { return nil }
        defer { evaluating.remove(symbol) }
        guard let value = constantExpression(initializer) else {
            failed.insert(symbol)
            return nil
        }
        let type = sema.symbols.propertyType(for: symbol) ?? sema.types.nullableAnyType
        let collector = ConstantCollector()
        let converted = collector.convertConstant(value, to: type, types: sema.types)
        sema.symbols.setConstValueExprKind(converted, for: symbol)
        sema.bindings.bindConstExprValue(initializer, value: converted)
        evaluated.insert(symbol)
        return converted
    }

    private func resolvedConstant(for expr: ExprID) -> KIRExprKind? {
        let callee = sema.bindings.callBinding(for: expr)?.chosenCallee
        let property = callee.flatMap {
            sema.symbols.accessorOwnerProperty(for: $0) ?? sema.symbols.parentSymbol(for: $0)
        }
        if let symbol = sema.bindings.identifierSymbol(for: expr) ?? property,
           let info = sema.symbols.symbol(symbol), info.kind == .property,
           info.flags.contains(.constValue) || Self.primitiveCompanionConstant(
               for: symbol, symbols: sema.symbols, types: sema.types, interner: interner
           ) != nil
        {
            return constant(for: symbol)
        }
        if case let .intLiteral(value, _) = ast.arena.expr(expr),
           let type = sema.bindings.exprType(for: expr)
        {
            return ConstantCollector().convertConstant(.intLiteral(value), to: type, types: sema.types)
        }
        return nil
    }

    package static func primitiveCompanionConstant(
        for symbol: SymbolID, symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) -> KIRExprKind? {
        guard let info = symbols.symbol(symbol), info.kind == .property,
              info.fqName == [interner.intern("kotlin"), info.name],
              let receiver = symbols.extensionPropertyReceiverType(for: symbol),
              case let .classType(receiverClass) = types.kind(of: receiver),
              let owner = symbols.symbol(receiverClass.classSymbol)
        else { return nil }
        let knownNames = KnownCompilerNames(interner: interner)
        guard owner.fqName.count == 3, owner.fqName[0] == knownNames.kotlin,
              owner.fqName[2] == interner.intern("Companion") else { return nil }
        let primitiveName = interner.resolve(owner.fqName[1])
        let member = interner.resolve(info.name)
        let sizeBits: [String: Int64] = [
            "Byte": 8, "UByte": 8, "Short": 16, "UShort": 16, "Int": 32, "UInt": 32,
            "Float": 32, "Long": 64, "ULong": 64, "Double": 64,
        ]
        if let bits = sizeBits[primitiveName], member == "SIZE_BITS" || member == "SIZE_BYTES" {
            return .intLiteral(member == "SIZE_BITS" ? bits : bits / 8)
        }
        switch (primitiveName, member) {
        case ("Char", "MIN_VALUE"): return .charLiteral(0)
        case ("Char", "MAX_VALUE"): return .charLiteral(65535)
        case ("Byte", "MIN_VALUE"): return .intLiteral(-128)
        case ("Byte", "MAX_VALUE"): return .intLiteral(127)
        case ("Short", "MIN_VALUE"): return .intLiteral(-32768)
        case ("Short", "MAX_VALUE"): return .intLiteral(32767)
        case ("Int", "MIN_VALUE"): return .intLiteral(Int64(Int32.min))
        case ("Int", "MAX_VALUE"): return .intLiteral(Int64(Int32.max))
        case ("Long", "MIN_VALUE"): return .longLiteral(Int64.min)
        case ("Long", "MAX_VALUE"): return .longLiteral(Int64.max)
        case ("UByte", "MIN_VALUE"), ("UShort", "MIN_VALUE"), ("UInt", "MIN_VALUE"):
            return .uintLiteral(0)
        case ("UByte", "MAX_VALUE"): return .uintLiteral(UInt64(UInt8.max))
        case ("UShort", "MAX_VALUE"): return .uintLiteral(UInt64(UInt16.max))
        case ("UInt", "MAX_VALUE"): return .uintLiteral(UInt64(UInt32.max))
        case ("ULong", "MIN_VALUE"): return .ulongLiteral(0)
        case ("ULong", "MAX_VALUE"): return .ulongLiteral(UInt64.max)
        case ("Float", "MIN_VALUE"): return .floatLiteral(Double(Float.leastNonzeroMagnitude))
        case ("Float", "MAX_VALUE"): return .floatLiteral(Double(Float.greatestFiniteMagnitude))
        case ("Float", "POSITIVE_INFINITY"): return .floatLiteral(.infinity)
        case ("Float", "NEGATIVE_INFINITY"): return .floatLiteral(-.infinity)
        case ("Float", "NaN"): return .floatLiteral(Double(Float(bitPattern: 0x7FC0_0000)))
        case ("Double", "MIN_VALUE"): return .doubleLiteral(Double.leastNonzeroMagnitude)
        case ("Double", "MAX_VALUE"): return .doubleLiteral(Double.greatestFiniteMagnitude)
        case ("Double", "POSITIVE_INFINITY"): return .doubleLiteral(.infinity)
        case ("Double", "NEGATIVE_INFINITY"): return .doubleLiteral(-.infinity)
        case ("Double", "NaN"): return .doubleLiteral(Double(bitPattern: 0x7FF8_0000_0000_0000))
        default: return nil
        }
    }
}
