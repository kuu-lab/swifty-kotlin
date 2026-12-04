import Foundation

extension JVMFunctionBuilder {
    func prepareTailrec() throws {
        guard declaration.isTailrec, let functionSymbol else { return }
        let isExtension = program.extensionSymbols.contains(functionSymbol)
        let hasMethod = program.methods[functionSymbol] != nil
        func visit(_ id: ExprID, result: Bool) {
            TailrecPositionWalker.visit(id, in: arena, isValuePosition: result) { candidate in
                guard let node = arena.expr(candidate) else { return }
                let (isSafeCall, memberReceiver): (Bool, ExprID?) = switch node {
                case .safeMemberCall: (true, nil)
                case let .memberCall(receiver, _, _, _, _): (false, receiver)
                default: (false, nil)
                }
                let receiverIsThis = if let memberReceiver, case .thisRef = arena.expr(memberReceiver) {
                    true
                } else {
                    false
                }
                let receiverSymbol = memberReceiver.flatMap { program.sema.bindings.identifierSymbol(for: $0) }
                let receiverBindingMatches = receiverSymbol.map {
                    contextualReceivers[$0]?.slot == thisValue?.slot
                } ?? true
                let input = JVMTailrecCandidateInput(
                    isSelfCall: program.sema.bindings.callBinding(for: candidate)?.chosenCallee == functionSymbol ? 1 : 0,
                    isExtension: isExtension ? 1 : 0,
                    isSafeCall: isSafeCall ? 1 : 0,
                    isMemberCall: memberReceiver != nil ? 1 : 0,
                    hasMethod: hasMethod ? 1 : 0,
                    receiverIsThis: receiverIsThis ? 1 : 0,
                    receiverBindingMatches: receiverBindingMatches ? 1 : 0
                )
                if LeanParser.isJVMTailrecCandidate(input) { tailrecCalls.insert(candidate) }
            }
        }
        switch declaration.body {
        case let .expr(body, _): visit(body, result: true)
        case let .block(body, _):
            for (index, expression) in body.enumerated() {
                visit(expression, result: reference.result == .unit && index == body.count - 1)
            }
        case .unit: break
        }
        guard !tailrecCalls.isEmpty else { return }
        tailrecParameters = try declaration.valueParams.map { try lookup($0.name).value }
        let entry = label()
        tailrecEntry = entry
        mark(entry)
    }

    func emitTailrec(_ id: ExprID, symbol: SymbolID, dispatch: JVMValue?, prefix: [JVMValue], values: [JVMValue], masks: [UInt32]) throws -> Bool {
        guard tailrecCalls.contains(id), symbol == functionSymbol, let entry = tailrecEntry else { return false }
        let hasOmittedArguments = masks.contains { $0 != 0 }
        let binding = hasOmittedArguments ? program.sema.bindings.callBinding(for: id) : nil
        let defaultOwner = binding.map { program.defaultOwner($0.defaultArgumentOwner ?? symbol) }
        let defaults = JVMTailrecDefaultsInput(
            hasOmittedArguments: hasOmittedArguments ? 1 : 0,
            hasBinding: binding != nil ? 1 : 0,
            ownerMatches: defaultOwner == symbol ? 1 : 0
        )
        guard LeanParser.allowsJVMTailrecDefaults(defaults) else { return false }
        func snapshot(_ source: JVMValue) throws -> JVMValue {
            let result = try value(source.type)
            instructions.append(.copy(source, result))
            return result
        }
        let inputs = try values.map(snapshot)
        let receiver = try prefix.first.map(snapshot)
        let target = try dispatch.map(snapshot)
        if hasOmittedArguments {
            let savedScopes = scopes, savedExtension = extensionValue, savedContexts = contextualReceivers
            scopes = [[:]]
            extensionValue = receiver ?? extensionValue
            if let functionSymbol, let receiver = extensionValue ?? target ?? thisValue {
                contextualReceivers[SyntheticSymbolScheme.receiverParameterSymbol(for: functionSymbol)] = receiver
            }
            defer { scopes = savedScopes; extensionValue = savedExtension; contextualReceivers = savedContexts }
            let maskValues = try masks.map { try constant(.int(Int32(bitPattern: $0)), .int) }
            try program.applyDefaults(self, parameters: declaration.valueParams, inputs: inputs, masks: maskValues)
        }
        if let receiver, let extensionValue { instructions.append(.copy(try convert(receiver, to: extensionValue.type), extensionValue)) }
        if let target, let thisValue { instructions.append(.copy(try convert(target, to: thisValue.type), thisValue)) }
        for (source, parameter) in zip(inputs, tailrecParameters) {
            instructions.append(.copy(try convert(source, to: parameter.type), parameter))
        }
        // Constructor arguments may return before their receiver is initialized.
        // Clear those escaping allocations before the verifier sees a backedge.
        if !pendingAllocations.isEmpty { instructions.append(.abandonAllocations(pendingAllocations)) }
        jump(entry)
        return true
    }
}
