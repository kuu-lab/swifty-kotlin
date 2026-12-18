enum JVMScalarDivisionPlan: UInt8 {
    case unavailable = 0
    case jdk = 1
    case floatingModulo = 2

    enum Operation: UInt8 {
        case floorDiv = 1
        case mod = 2
    }

    enum Carrier: UInt8 {
        case unsupported = 0
        case byte = 1
        case short = 2
        case int = 3
        case long = 4
        case float = 5
        case double = 6

        init(_ type: JVMValueType?) {
            switch type {
            case .byte: self = .byte
            case .short: self = .short
            case .int: self = .int
            case .long: self = .long
            case .float: self = .float
            case .double: self = .double
            default: self = .unsupported
            }
        }
    }

    enum Declaration: UInt8 {
        case unbound = 0
        case nonUser = 1
        case user = 2
        case missing = 3
    }

    enum Label: UInt8 {
        case positional = 0
        case other = 1
        case named = 2

        init(_ name: String?) {
            switch name {
            case nil: self = .positional
            case "other": self = .other
            default: self = .named
            }
        }
    }

    init(_ input: JVMScalarDivisionInput) {
        let result = requireLeanResult(LeanParser.bindings?.scalars.jVMScalarDivision.call(input))
        self = requireLeanResult(Self(rawValue: result.plan))
    }
}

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
        let plan = JVMScalarDivisionPlan(JVMScalarDivisionInput(
            operation: operation.rawValue,
            receiver: JVMScalarDivisionPlan.Carrier(sourceType).rawValue,
            argument: JVMScalarDivisionPlan.Carrier(argumentType).rawValue,
            argumentCount: UInt64(args.count),
            isSpread: argument?.isSpread == true ? 1 : 0,
            label: label.rawValue,
            declaration: declaration.rawValue,
            nameCount: UInt64(name.count),
            isKotlinPackage: name.first == knownNames.kotlin ? 1 : 0,
            member: member?.rawValue ?? 0,
            owner: JVMScalarDivisionPlan.Carrier(owner).rawValue
        ))
        guard plan != .unavailable, let argument, let argumentType else { return nil }
        return (plan, argument, argumentType)
    }
}
