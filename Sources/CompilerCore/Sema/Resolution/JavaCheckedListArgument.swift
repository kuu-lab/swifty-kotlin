extension OverloadResolver {
    func javaCheckedListCall(
        _ call: CallExpr, symbol: SemanticSymbol, signature: FunctionSignature, ctx: SemaModule
    ) -> CallExpr {
        guard let interner = ctx.interner,
              symbol.fqName == KnownCompilerNames(interner: interner).javaUtilCollectionsCheckedListFQName,
              ctx.bundledIndex.contains(ownerFQName: Array(symbol.fqName.dropLast()), name: symbol.name, arity: 2),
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
