package final class ConstPropertyEvaluator {
    private let ast: ASTModule
    private let sema: SemaModule
    private let interner: StringInterner
    private let sourceManager: SourceManager?
    private var properties: [SymbolID: PropertyDecl] = [:]
    private var collected: Set<DeclID> = []
    private var evaluating: Set<SymbolID> = []
    private var evaluated: Set<SymbolID> = []
    private var failed: Set<SymbolID> = []

    init(ast: ASTModule, sema: SemaModule, interner: StringInterner, sourceManager: SourceManager? = nil) {
        self.ast = ast
        self.sema = sema
        self.interner = interner
        self.sourceManager = sourceManager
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
                LeanParser.canFoldConstMemberCall(
                    expr, ast: ast, sema: sema, interner: interner, sourceManager: sourceManager
                )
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
              owner.fqName[2] == knownNames.companion else { return nil }
        let builtinNames = BuiltinTypeNames(interner: interner)
        let primitiveName = owner.fqName[1]
        let member = info.name
        let sizeBits: [InternedString: Int64] = [
            builtinNames.byte: 8, builtinNames.ubyte: 8, builtinNames.short: 16, builtinNames.ushort: 16, builtinNames.int: 32, builtinNames.uint: 32,
            builtinNames.float: 32, builtinNames.long: 64, builtinNames.ulong: 64, builtinNames.double: 64,
        ]
        if let bits = sizeBits[primitiveName], member == knownNames.sizeBits || member == knownNames.sizeBytes {
            return .intLiteral(member == knownNames.sizeBits ? bits : bits / 8)
        }
        switch (primitiveName, member) {
        case (builtinNames.char, knownNames.minValue): return .charLiteral(0)
        case (builtinNames.char, knownNames.maxValue): return .charLiteral(65535)
        case (builtinNames.byte, knownNames.minValue): return .intLiteral(-128)
        case (builtinNames.byte, knownNames.maxValue): return .intLiteral(127)
        case (builtinNames.short, knownNames.minValue): return .intLiteral(-32768)
        case (builtinNames.short, knownNames.maxValue): return .intLiteral(32767)
        case (builtinNames.int, knownNames.minValue): return .intLiteral(Int64(Int32.min))
        case (builtinNames.int, knownNames.maxValue): return .intLiteral(Int64(Int32.max))
        case (builtinNames.long, knownNames.minValue): return .longLiteral(Int64.min)
        case (builtinNames.long, knownNames.maxValue): return .longLiteral(Int64.max)
        case (builtinNames.ubyte, knownNames.minValue), (builtinNames.ushort, knownNames.minValue), (builtinNames.uint, knownNames.minValue):
            return .uintLiteral(0)
        case (builtinNames.ubyte, knownNames.maxValue): return .uintLiteral(UInt64(UInt8.max))
        case (builtinNames.ushort, knownNames.maxValue): return .uintLiteral(UInt64(UInt16.max))
        case (builtinNames.uint, knownNames.maxValue): return .uintLiteral(UInt64(UInt32.max))
        case (builtinNames.ulong, knownNames.minValue): return .ulongLiteral(0)
        case (builtinNames.ulong, knownNames.maxValue): return .ulongLiteral(UInt64.max)
        case (builtinNames.float, knownNames.minValue): return .floatLiteral(Double(Float.leastNonzeroMagnitude))
        case (builtinNames.float, knownNames.maxValue): return .floatLiteral(Double(Float.greatestFiniteMagnitude))
        case (builtinNames.float, knownNames.positiveInfinity): return .floatLiteral(.infinity)
        case (builtinNames.float, knownNames.negativeInfinity): return .floatLiteral(-.infinity)
        case (builtinNames.float, knownNames.nan): return .floatLiteral(Double(Float(bitPattern: 0x7FC0_0000)))
        case (builtinNames.double, knownNames.minValue): return .doubleLiteral(Double.leastNonzeroMagnitude)
        case (builtinNames.double, knownNames.maxValue): return .doubleLiteral(Double.greatestFiniteMagnitude)
        case (builtinNames.double, knownNames.positiveInfinity): return .doubleLiteral(.infinity)
        case (builtinNames.double, knownNames.negativeInfinity): return .doubleLiteral(-.infinity)
        case (builtinNames.double, knownNames.nan): return .doubleLiteral(Double(bitPattern: 0x7FF8_0000_0000_0000))
        default: return nil
        }
    }
}
