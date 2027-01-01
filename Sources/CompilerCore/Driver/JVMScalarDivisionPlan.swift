extension JVMFunctionBuilder {
    func scalarDivisionPlan(
        _ operation: JVMScalarDivisionPlan.Operation,
        sourceType: JVMValueType,
        args: [CallArgument],
        id: ExprID
    ) -> (plan: JVMScalarDivisionPlan, argument: CallArgument, argumentType: JVMValueType)? {
        let argument = args.first
        let argumentType = argument.flatMap { (try? program.expressionType($0.expr))?.numericCarrier }
        let selected = program.sema.bindings.callBinding(for: id)?.chosenCallee
            ?? program.sema.bindings.identifierSymbol(for: id)
        let symbol = selected.flatMap { program.sema.symbols.symbol($0) }
        let declaration: JVMScalarDivisionPlan.Declaration
        if let symbol {
            let origin = symbol.declSite.map { context.sourceManager.origin(of: $0.start.file) }
            declaration = origin == .user ? .user : .nonUser
        } else {
            declaration = selected == nil ? .unbound : .missing
        }

        let name = symbol?.fqName ?? []
        let knownNames = KnownCompilerNames(interner: context.interner)
        let member: JVMScalarDivisionPlan.Operation? = switch name.last {
        case knownNames.floorDiv: .floorDiv
        case knownNames.mod: .mod
        default: nil
        }
        let owner = name.dropFirst().first.flatMap {
            BuiltinTypeNames(interner: context.interner).primitiveType(for: $0)
        }.map(JVMValueType.primitive)
        let label = JVMScalarDivisionPlan.Label(argument?.label.map(context.interner.resolve))
        let plan = JVMScalarDivisionPlan(
            operation: operation,
            receiver: JVMScalarDivisionPlan.Carrier(sourceType),
            argument: JVMScalarDivisionPlan.Carrier(argumentType),
            argumentCount: UInt64(args.count),
            isSpread: argument?.isSpread == true,
            label: label,
            declaration: declaration,
            nameCount: UInt64(name.count),
            isKotlinPackage: name.first == knownNames.kotlin,
            member: member,
            owner: JVMScalarDivisionPlan.Carrier(owner)
        )
        guard plan != .unavailable, let argument, let argumentType else { return nil }
        return (plan, argument, argumentType)
    }
}
