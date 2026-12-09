extension JVMFunctionBuilder {
    func stdlibBitIntrinsic(_ callee: SymbolID, args: [CallArgument]) throws -> LeanParser.JVMBitIntrinsic? {
        let symbols = program.sema.symbols
        guard let symbol = symbols.symbol(callee),
              let declaredReceiver = symbols.functionSignature(for: callee)?.receiverType
        else { return nil }

        let file = symbol.declSite?.start.file
        let origin: LeanParser.JVMBitIntrinsicOrigin
        if let file, context.jvmImports?.declarationFiles.contains(file) == true {
            origin = .classpath
        } else {
            origin = switch file.flatMap({ context.sourceManager.origin(of: $0) }) {
            case .bundledStdlib: .bundledStdlib
            case .residualStdlib: .residualStdlib
            case .user: .user
            case nil: .synthetic
            }
        }

        let types = program.sema.types
        let receiver: LeanParser.JVMBitIntrinsicReceiver = switch types.kind(of: program.specialized(declaredReceiver)) {
        case .primitive(.float, .nonNull): .float
        case .primitive(.double, .nonNull): .double
        default: .other
        }

        let companion: [InternedString]
        if case let .classType(type) = types.kind(of: declaredReceiver) {
            companion = symbols.symbol(type.classSymbol)?.fqName ?? []
        } else {
            companion = []
        }
        return try LeanParser.jvmBitIntrinsic(
            callee: symbol.fqName.map(context.interner.resolve), origin: origin, receiver: receiver,
            companion: companion.map(context.interner.resolve), argumentCount: args.count, spread: args.first?.isSpread ?? false
        )
    }

    func emitFromBits(_ intrinsic: LeanParser.JVMBitIntrinsic, argument: ExprID, receiver: ExprID?, id: ExprID) throws -> JVMValue? {
        if let receiver { _ = try expression(receiver, discarded: true) }
        return try emitBitIntrinsic(intrinsic, operand: requireValue(argument), id: id)
    }

    func emitBitIntrinsic(_ intrinsic: LeanParser.JVMBitIntrinsic, operand: JVMValue, id: ExprID) throws -> JVMValue? {
        let method = intrinsic.method
        return try jdkCall(
            method.owner, method.name, [method.parameter], method.result, arguments: [operand],
            resolved: program.expressionType(id)
        )
    }
}
