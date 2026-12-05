extension TypeCheckDriver {
    func validateJVMSequenceSuspensionContexts(inlineLambdaArguments: Set<ExprID>, suspendLambdaArguments: Set<ExprID>) {
        guard sema.requiresResolvedLibraryCalls else { return }
        let knownNames = KnownCompilerNames(interner: interner)
        let scope = sema.symbols.lookup(fqName: knownNames.kotlinSequencesSequenceScopeFQName)
        let builder = knownNames.kotlinSequencesBuilderIteratorFQName
        let builderSuspensions = [interner.intern("yield"), interner.intern("yieldAll")]

        func isScope(_ type: TypeID?, visiting: Set<SymbolID> = []) -> Bool {
            guard let type, let scope else { return false }
            switch sema.types.kind(of: sema.types.makeNonNullable(type)) {
            case let .classType(t): return sema.types.isNominalSubtypeSymbol(t.classSymbol, of: scope)
            case let .typeParam(t):
                guard !visiting.contains(t.symbol) else { return false }
                return sema.symbols.typeParameterUpperBounds(for: t.symbol).contains { isScope($0, visiting: visiting.union([t.symbol])) }
            case let .intersection(parts): return parts.contains { isScope($0, visiting: visiting) }
            default: return false
            }
        }

        func functionType(_ type: TypeID?) -> FunctionType? {
            guard let type, case let .functionType(function) = sema.types.kind(of: type) else { return nil }
            return function
        }

        func receiverWord(_ symbol: SymbolID?) -> UInt64 {
            symbol.map { UInt64(UInt32(bitPattern: $0.rawValue)) + 1 } ?? 0
        }

        for id in callSuspensionContexts.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let context = callSuspensionContexts[id], !suspendingCallNames(for: id).isEmpty else { continue }
            let function = context.function.flatMap { sema.symbols.functionSignature(for: $0) }
            let functionReceiver = function?.receiverType.flatMap { _ in
                context.function.map { SyntheticSymbolScheme.receiverParameterSymbol(for: $0) }
            }
            let ownerName = context.function.flatMap { sema.symbols.symbol($0)?.fqName }
            let stdlibBuilder = sema.isJVMStdlibBuild && ownerName.map {
                $0.count == builder.count + 1 && $0.starts(with: builder) && builderSuspensions.contains($0[builder.count])
            } == true

            var lambdaWords: [UInt64] = []
            lambdaWords.reserveCapacity(context.lambdas.count * 5)
            for lambda in context.lambdas {
                let type = functionType(sema.bindings.exprType(for: lambda))
                let receiver = type?.receiver.map { _ in SyntheticSymbolScheme.lambdaReceiverSymbol(for: lambda) }
                lambdaWords.append(contentsOf: [
                    receiverWord(receiver),
                    isScope(type?.receiver) ? 1 : 0,
                    type?.isSuspend == true ? 1 : 0,
                    suspendLambdaArguments.contains(lambda) ? 1 : 0,
                    inlineLambdaArguments.contains(lambda) ? 1 : 0,
                ])
            }

            let binding = sema.bindings.callBinding(for: id)
            let callee = binding?.chosenCallee
            let signature = callee.flatMap { sema.symbols.functionSignature(for: $0) }
            let parent = callee.flatMap { sema.symbols.parentSymbol(for: $0) }.flatMap { sema.symbols.symbol($0) }
            let callable = functionType(sema.bindings.callableValueCallBinding(for: id)?.functionType)
            let expression = ast.arena.expr(id)
            var hasReceiverArgument = false
            if let callable, case let .call(_, _, arguments, _) = expression {
                hasReceiverArgument = arguments.count == callable.params.count + 1
            }

            let receiverKind: JVMSequenceReceiverKind
            let receiverBinding: SymbolID?
            switch expression {
            case let .memberCall(object, _, _, _, _):
                if case .thisRef = ast.arena.expr(object) {
                    receiverKind = .explicitThis
                    receiverBinding = sema.bindings.identifierSymbol(for: object)
                } else {
                    receiverKind = .other
                    receiverBinding = nil
                }
            case .safeMemberCall:
                receiverKind = .other
                receiverBinding = nil
            default:
                receiverKind = .implicit
                receiverBinding = sema.bindings.implicitExtensionReceiver(for: id)
            }

            let position = UInt64(UInt32(bitPattern: id.rawValue)) + 1
            guard let result = LeanParser.runScan(JVMSequenceSuspensionInput(
                lambdaWords: lambdaWords,
                position: position,
                functionReceiver: receiverWord(functionReceiver),
                functionReceiverIsScope: isScope(function?.receiverType),
                functionIsSuspend: function?.isSuspend == true,
                receiverKind: receiverKind.rawValue,
                receiverBinding: receiverWord(receiverBinding),
                outerReceiver: receiverWord(sema.bindings.implicitReceiverOuterReceiver(for: id)),
                dispatchReceiver: receiverWord(binding?.dispatchReceiverSymbol),
                memberExtension: callee.flatMap { sema.symbols.memberExtensionOwnerSymbol(for: $0) } != nil,
                scopeMember: parent?.fqName == knownNames.kotlinSequencesSequenceScopeFQName,
                scopeExtension: isScope(signature?.receiverType),
                scopeCallable: isScope(callable?.receiver),
                hasReceiverArgument: hasReceiverArgument,
                stdlibBuilder: stdlibBuilder
            )), result.position == 0 || result.position == position else {
                diagnostics.error("KSWIFTK-ICE-0001", "Lean JVM sequence suspension validation is unavailable.", range: ast.arena.exprRange(id))
                return
            }
            if result.position != 0 {
                let rejected = ExprID(rawValue: Int32(bitPattern: UInt32(result.position - 1)))
                diagnostics.error("KSWIFTK-SEMA-0310", "Restricted SequenceScope suspension may only call suspending members or extensions on the same receiver.", range: ast.arena.exprRange(rejected))
            }
        }
    }
}

private enum JVMSequenceReceiverKind: UInt8 {
    case implicit = 0
    case explicitThis = 1
    case other = 2
}
