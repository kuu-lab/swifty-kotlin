extension SemaModule {
    func overloadBundledMemberExists(_ key: BundledMemberKey) -> Bool {
        let present = bundledIndex.contains(key)
        symbols.recordOverloadBundledMemberRead(key, present: present)
        return present
    }
}

extension OverloadResolver {
    func javaCheckedListCall(
        _ call: CallExpr, symbol: SemanticSymbol, signature: FunctionSignature, ctx: SemaModule
    ) -> CallExpr {
        guard let interner = ctx.interner,
              symbol.fqName == KnownCompilerNames(interner: interner).javaUtilCollectionsCheckedListFQName,
              ctx.overloadBundledMemberExists(BundledMemberKey(ownerFQName: Array(symbol.fqName.dropLast()), name: symbol.name, arity: 2)),
              signature.parameterTypes.count == 2, call.args.count == 2,
              case let .classType(parameter) = ctx.types.kind(of: signature.parameterTypes[0]),
              let mutableList = ctx.symbols.lookup(fqName: ["kotlin", "collections", "MutableList"].map(interner.intern)),
              parameter.classSymbol == mutableList,
              let list = ctx.symbols.lookup(fqName: ["kotlin", "collections", "List"].map(interner.intern))
        else { return call }
        let originalType = call.args[0].type
        var nodes = [originalType]
        var positions = [originalType: 0]
        var offset = 0
        var input: [UInt64] = [0]
        while offset < nodes.count {
            let current = nodes[offset]
            offset += 1
            let children: [TypeID]
            switch ctx.types.kind(of: current) {
            case let .typeParam(parameter):
                children = parameter.capture.map { [$0.upper] }
                    ?? ctx.symbols.typeParameterUpperBounds(for: parameter.symbol)
            case let .intersection(parts):
                children = parts
            default:
                children = []
            }
            input.append(UInt64(children.count))
            for child in children {
                if let position = positions[child] {
                    input.append(UInt64(position))
                } else {
                    let position = nodes.count
                    positions[child] = position
                    nodes.append(child)
                    input.append(UInt64(position))
                }
            }
        }
        input[0] = UInt64(nodes.count)
        let arguments = LeanParser.javaCheckedListArguments(input) { index in
            guard case let .classType(argument) = ctx.types.kind(of: nodes[index]) else { return nil }
            return ctx.types.liftedNominalSupertypeArgs(from: argument, to: list)
        }
        guard let arguments else { return call }
        let mapped = ctx.types.make(.classType(ClassType(
            classSymbol: mutableList, args: arguments, nullability: ctx.types.nullability(of: originalType)
        )))
        return call.replacingArgumentTypes([0: mapped])
    }
}

extension FunctionSignature {
    func javaCollectionViewTypes(
        types: TypeSystem, argumentNullability: Nullability
    ) -> (input: ClassType, output: ClassType)? {
        guard parameterTypes.count == 1, !typeParameterSymbols.isEmpty,
              case let .classType(input) = types.kind(of: parameterTypes[0]),
              case let .classType(output) = types.kind(of: returnType),
              output.args.count == typeParameterSymbols.count, input.args.count >= output.args.count
        else { return nil }
        for (index, argument) in output.args.enumerated() {
            guard case let .invariant(type) = argument,
                  case let .typeParam(parameter) = types.kind(of: type),
                  parameter.nullability == argumentNullability, parameter.capture == nil,
                  parameter.symbol == typeParameterSymbols[index],
                  input.args[index] == .invariant(type) || input.args[index] == .out(type)
            else { return nil }
        }
        if input.args.count != output.args.count {
            guard input.args.count == 2, output.args.count == 1,
                  case .invariant = input.args[0], case let .out(value) = input.args[1],
                  case let .primitive(.boolean, nullability) = types.kind(of: value),
                  nullability == argumentNullability else { return nil }
        }
        return (input, output)
    }
}

extension OverloadResolver {
    private func isJavaCollectionsDeclaration(_ symbol: SemanticSymbol, ctx: SemaModule) -> Bool {
        guard symbol.fqName.count >= 4, let interner = ctx.interner,
              symbol.fqName.starts(with: KnownCompilerNames(interner: interner).javaUtilCollectionsPackageFQName)
        else { return false }
        if ctx.symbols.isJVMJavaMethod(symbol.id) { return true }
        guard symbol.fqName.count == 4 else { return false }
        return ctx.symbols.isImportedStdlibSymbol(symbol.id)
            || ctx.overloadBundledMemberExists(BundledMemberKey(
                ownerFQName: Array(symbol.fqName.dropLast()), name: symbol.name, arity: 1
            ))
    }

    func javaCollectionViewParameter(
        symbol: SemanticSymbol, signature: FunctionSignature, call: CallExpr, expectedType: TypeID?,
        typeVarBySymbol: [SymbolID: TypeVarID], ctx: SemaModule
    ) -> TypeID? {
        guard !call.explicitTypeArgs.isEmpty || expectedType != nil,
              let (input, output) = signature.javaCollectionViewTypes(types: ctx.types, argumentNullability: .platformType),
              isJavaCollectionsDeclaration(symbol, ctx: ctx)
        else { return nil }
        let variances = ctx.types.nominalTypeParameterVariances(for: input.classSymbol)
        var contextual: [TypeID: TypeID] = [:]
        if call.explicitTypeArgs.isEmpty, let expectedType,
           case let .classType(expected) = ctx.types.kind(of: expectedType),
           let lifted = ctx.types.liftedNominalSupertypeArgs(from: output, to: expected.classSymbol) {
            let expectedVariances = ctx.types.nominalTypeParameterVariances(for: expected.classSymbol)
            for (index, argument) in expected.args.enumerated() {
                guard lifted.indices.contains(index), case let .invariant(type) = lifted[index],
                      expectedVariances.indices.contains(index), expectedVariances[index] == .invariant,
                      case let .invariant(fixed) = argument else { continue }
                contextual[type] = fixed
            }
        }
        var bindings: [TypeVarID: TypeID] = [:]
        for (index, argument) in output.args.enumerated() {
            guard case let .invariant(type) = argument,
                  let variable = typeVarBySymbol[signature.typeParameterSymbols[index]] else { continue }
            let fixed: TypeID
            if call.explicitTypeArgs.indices.contains(index) {
                fixed = call.explicitTypeArgs[index]
            } else {
                guard let target = contextual[type],
                      variances.indices.contains(index),
                      case .out = applyDeclarationVariance(input.args[index], declarationVariance: variances[index])
                else { continue }
                fixed = target
            }
            guard fixed != .invalid, fixed != ctx.types.errorType,
                  ctx.types.nullability(of: fixed) == .nonNull, !ctx.types.containsCapturedTypes(fixed)
            else { continue }
            bindings[variable] = fixed
        }
        guard !bindings.isEmpty else { return nil }
        return ctx.types.substituteTypeParameters(
            in: signature.parameterTypes[0], substitution: bindings, typeVarBySymbol: typeVarBySymbol
        )
    }

    func javaCollectionsMapArgument(
        symbol: SemanticSymbol, signature: FunctionSignature, call: CallExpr, ctx: SemaModule
    ) -> (compatible: Bool, replacement: TypeID?) {
        guard signature.typeParameterSymbols.count == 1,
              let (parameter, result) = signature.javaCollectionViewTypes(types: ctx.types, argumentNullability: .platformType),
              parameter.args.count == 2,
              let interner = ctx.interner,
              parameter.classSymbol == ctx.symbols.lookup(fqName: ["kotlin", "collections", "MutableMap"].map(interner.intern)),
              result.classSymbol == ctx.symbols.lookup(fqName: ["kotlin", "collections", "MutableSet"].map(interner.intern)),
              isJavaCollectionsDeclaration(symbol, ctx: ctx)
        else { return (true, nil) }
        guard call.args.count == 1 else { return (false, nil) }
        let argumentType = call.args[0].type
        if case .nothing = ctx.types.kind(of: argumentType) { return (true, nil) }
        var pending = [argumentType]
        var visited: Set<TypeID> = []
        while let current = pending.popLast() {
            guard visited.insert(current).inserted else { continue }
            switch ctx.types.kind(of: current) {
            case let .typeParam(typeParameter):
                if let capture = typeParameter.capture {
                    pending.append(capture.upper)
                } else {
                    pending.append(contentsOf: ctx.symbols.typeParameterUpperBounds(for: typeParameter.symbol))
                }
            case let .intersection(parts):
                pending.append(contentsOf: parts)
            case let .classType(argument):
                let mutableArgs = ctx.types.liftedNominalSupertypeArgs(from: argument, to: parameter.classSymbol)
                let mapArgs: [TypeArg]
                if let mutableArgs {
                    mapArgs = mutableArgs
                } else if let map = ctx.symbols.lookup(fqName: ["kotlin", "collections", "Map"].map(interner.intern)),
                          let args = ctx.types.liftedNominalSupertypeArgs(from: argument, to: map) {
                    mapArgs = args
                } else {
                    continue
                }
                guard mapArgs.count == 2 else { continue }
                let mapValue: TypeID
                switch mapArgs[1] {
                case let .invariant(type), let .out(type): mapValue = type
                case .in, .star: continue
                }
                // Do not approximate a Boolean-bounded value parameter: Java
                // rejects it, even though Boolean and Boolean? are both valid.
                guard case .primitive(.boolean, _) = ctx.types.kind(of: mapValue) else { continue }
                if case let .invariant(key) = mapArgs[0] {
                    if !call.explicitTypeArgs.isEmpty,
                       case let .typeParam(typeParameter) = ctx.types.kind(of: key), typeParameter.capture != nil {
                        return (false, nil)
                    }
                    guard mutableArgs == nil else { return (true, nil) }
                    return (true, ctx.types.make(.classType(ClassType(
                        classSymbol: parameter.classSymbol, args: mapArgs,
                        nullability: ctx.types.nullability(of: argumentType)
                    ))))
                }
                guard call.explicitTypeArgs.isEmpty,
                      let keyParameter = ctx.types.nominalTypeParameterSymbols(for: parameter.classSymbol).first
                else { return (false, nil) }
                let lower: TypeID
                let upper: TypeID
                let writeForbidden: Bool
                switch mapArgs[0] {
                case let .out(type):
                    (lower, upper) = (ctx.types.nothingType, type)
                    writeForbidden = true
                case let .in(type):
                    (lower, upper) = (type, ctx.types.nullableAnyType)
                    writeForbidden = false
                case .star:
                    (lower, upper) = (ctx.types.nothingType, ctx.types.nullableAnyType)
                    writeForbidden = true
                case .invariant: return (true, nil)
                }
                let key = ctx.types.makeCapturedType(
                    parameter: keyParameter,
                    lower: lower,
                    upper: upper,
                    writeForbidden: writeForbidden
                )
                return (true, ctx.types.make(.classType(ClassType(
                    classSymbol: parameter.classSymbol, args: [.invariant(key), mapArgs[1]],
                    nullability: ctx.types.nullability(of: argumentType)
                ))))
            default: continue
            }
        }
        return (false, nil)
    }
}
