public extension TypeSystem {
    func displayName(of type: TypeID, symbols: SymbolTable, interner: StringInterner) -> String {
        renderDisplayName(of: type, symbols: symbols, interner: interner)
    }
}

extension TypeSystem {
    func renderDisplayName(
        of type: TypeID,
        symbols: SymbolTable,
        interner: StringInterner,
        reflectionModule: SemaModule? = nil
    ) -> String {
        var display = TypeDisplayInput(types: self, symbols: symbols, interner: interner)
        display.append(type, reflectionModule: reflectionModule)
        return LeanParser.renderTypeDisplay(nodes: display.nodes, names: display.names)
    }
}

private struct TypeDisplayInput {
    private enum Form: UInt64 {
        case error = 0
        case unit = 1
        case builtin = 2
        case name = 3
        case nominal = 4
        case function = 5
        case intersection = 6
        case kClass = 7
        case covariant = 8
        case contravariant = 9
        case star = 10
    }

    let types: TypeSystem
    let symbols: SymbolTable
    let interner: StringInterner
    private(set) var nodes: [UInt64] = []
    private(set) var names: [UInt8] = []

    mutating func append(_ type: TypeID, reflectionModule: SemaModule?) {
        let reflects = reflectionModule != nil
        switch types.kind(of: type) {
        case .error:
            append(.error, reflects: reflects)
        case .unit:
            append(.unit, reflects: reflects)
        case .nullableUnit:
            append(.unit, reflects: reflects, nullability: .nullable)
        case .platformUnit:
            append(.unit, reflects: reflects, nullability: .platformType)
        case let .nothing(nullability):
            append(.builtin, reflects: reflects, nullability: nullability, name: "Nothing")
        case let .any(nullability):
            append(.builtin, reflects: reflects, nullability: nullability, name: "Any")
        case let .stringStruct(nullability):
            append(.builtin, reflects: reflects, nullability: nullability, name: "String")
        case let .primitive(primitive, nullability):
            append(.builtin, reflects: reflects, nullability: nullability, name: primitive.kotlinName)
        case let .classType(classType):
            if let reflectionModule {
                let qualifiedName = symbols.symbol(classType.classSymbol).map {
                    RuntimeTypeCheckToken.reflectionQualifiedName(of: $0, sema: reflectionModule, interner: interner)
                }
                if let qualifiedName, !qualifiedName.isEmpty {
                    append(.name, reflects: reflects, name: qualifiedName)
                } else {
                    append(type, reflectionModule: nil)
                }
            } else {
                let name = symbolDisplayName(classType.classSymbol) ?? "Class#\(classType.classSymbol.rawValue)"
                append(.name, reflects: reflects, name: name)
            }
            for argument in classType.args {
                append(argument, reflectionModule: reflectionModule)
            }
            append(.nominal, reflects: reflects, nullability: classType.nullability, childCount: 1 + classType.args.count)
        case let .typeParam(typeParam):
            let name = reflects
                ? symbols.symbol(typeParam.symbol).map { interner.resolve($0.name) } ?? "T"
                : symbolDisplayName(typeParam.symbol) ?? "T#\(typeParam.symbol.rawValue)"
            append(.name, reflects: reflects, nullability: typeParam.nullability, name: name)
        case let .functionType(functionType):
            for context in functionType.contextReceivers {
                append(context, reflectionModule: reflectionModule)
            }
            if let receiver = functionType.receiver {
                append(receiver, reflectionModule: reflectionModule)
            }
            for parameter in functionType.params {
                append(parameter, reflectionModule: reflectionModule)
            }
            append(functionType.returnType, reflectionModule: reflectionModule)
            let contextCount = functionType.contextReceivers.count
            let hasReceiver = functionType.receiver != nil
            append(
                .function, reflects: reflects, nullability: functionType.nullability,
                childCount: contextCount + (hasReceiver ? 1 : 0) + functionType.params.count + 1,
                contextCount: contextCount, hasReceiver: hasReceiver, isSuspend: functionType.isSuspend
            )
        case let .kClassType(kClassType):
            append(kClassType.argument, reflectionModule: reflectionModule)
            append(.kClass, reflects: reflects, nullability: kClassType.nullability, childCount: 1)
        case let .intersection(parts):
            for part in parts {
                append(part, reflectionModule: reflectionModule)
            }
            append(.intersection, reflects: reflects, childCount: parts.count)
        }
    }

    private mutating func append(_ argument: TypeArg, reflectionModule: SemaModule?) {
        let reflects = reflectionModule != nil
        switch argument {
        case let .invariant(type):
            append(type, reflectionModule: reflectionModule)
        case let .out(type):
            append(type, reflectionModule: reflectionModule)
            append(.covariant, reflects: reflects, childCount: 1)
        case let .in(type):
            append(type, reflectionModule: reflectionModule)
            append(.contravariant, reflects: reflects, childCount: 1)
        case .star:
            append(.star, reflects: reflects)
        }
    }

    private mutating func append(
        _ form: Form,
        reflects: Bool,
        nullability: Nullability = .nonNull,
        name: String = "",
        childCount: Int = 0,
        contextCount: Int = 0,
        hasReceiver: Bool = false,
        isSuspend: Bool = false
    ) {
        let nullabilityTag: UInt64 = switch nullability {
        case .nonNull: 0
        case .nullable: 1
        case .platformType: 2
        }
        let bytes = name.utf8
        names.append(contentsOf: bytes)
        nodes.append(contentsOf: [
            form.rawValue, reflects ? 1 : 0, nullabilityTag, UInt64(bytes.count),
            UInt64(childCount), UInt64(contextCount), hasReceiver ? 1 : 0, isSuspend ? 1 : 0,
        ])
    }

    private func symbolDisplayName(_ symbol: SymbolID) -> String? {
        guard let sym = symbols.symbol(symbol) else { return nil }
        let short = interner.resolve(sym.name)
        if !short.isEmpty { return short }
        if let last = sym.fqName.last {
            let resolved = interner.resolve(last)
            if !resolved.isEmpty { return resolved }
        }
        return nil
    }
}
