import Foundation

extension JVMFunctionBuilder {
    func stringCompanionFormatCall(_ symbolID: SymbolID, receiver: ExprID?, args: [CallArgument], id: ExprID) throws -> JVMIntrinsicResult? {
        guard let symbol = program.sema.symbols.symbol(symbolID) else { return nil }
        // This helper sits on the common intrinsic path. The interner-ID check
        // is only a cheap prefilter; Lean still performs the authoritative
        // exact-name and exact-owner applicability decision.
        guard symbol.name == program.knownNames.format else { return nil }
        let parentFQName = program.sema.symbols.parentSymbol(for: symbolID)
            .flatMap { program.sema.symbols.symbol($0) }?.fqName ?? []
        let spreadFlags = args.dropFirst().map(\.isSpread)
        guard let decision = LeanJVMStringFormatPlan.decision(
            symbolName: symbol.name,
            parentFQName: parentFQName,
            argumentCount: args.count,
            hasReceiver: receiver != nil,
            spreadFlags: spreadFlags,
            knownNames: program.knownNames
        ) else {
            throw fail("Lean JVM String format planner is unavailable.", id)
        }
        guard case let .applicable(steps) = decision else { return nil }

        // Execute only the ordered plan authorized by Lean. In particular,
        // each spread array is copied before any later argument expression runs.
        var formatValue: JVMValue?
        var varargInputs: [(JVMValue, Bool)] = []
        var pendingSpreads: [Int: JVMValue] = [:]
        var objectArray: JVMValue?
        var result: JVMValue?
        var didCall = false

        func varargArgument(_ index: Int) throws -> CallArgument {
            let argumentIndex = index + 1
            guard args.indices.contains(argumentIndex) else {
                throw fail("Invalid Lean JVM String format argument index.", id)
            }
            return args[argumentIndex]
        }

        for step in steps {
            switch step {
            case .evaluateReceiver:
                guard let receiver else { throw fail("Lean JVM String format plan has no receiver.", id) }
                _ = try expression(receiver, discarded: true)
            case .evaluateFormat:
                guard let first = args.first else { throw fail("Lean JVM String format plan has no format argument.", id) }
                formatValue = try convert(requireValue(first.expr), to: .string)
            case let .evaluateValue(index):
                let argument = try varargArgument(index)
                let value = try requireValue(argument.expr)
                varargInputs.append((value, false))
            case let .evaluateSpread(index):
                let argument = try varargArgument(index)
                pendingSpreads[index] = try requireValue(argument.expr)
            case let .snapshotSpread(index):
                guard let value = pendingSpreads.removeValue(forKey: index) else {
                    throw fail("Lean JVM String format snapshot has no spread value.", id)
                }
                let snapshot = try textVararg([(value, true)], element: .reference("java/lang/Object", nullable: true))
                varargInputs.append((snapshot, true))
            case .packObjectArray:
                guard pendingSpreads.isEmpty else { throw fail("Lean JVM String format spread value was not snapshotted.", id) }
                objectArray = try textVararg(varargInputs, element: .reference("java/lang/Object", nullable: true))
            case .callJDKFormat:
                guard let formatValue, let objectArray else {
                    throw fail("Lean JVM String format call is missing its inputs.", id)
                }
                result = try jdkCall(
                    "java/lang/String",
                    "format",
                    [.string, .reference("[Ljava/lang/Object;", nullable: false)],
                    .string,
                    arguments: [formatValue, objectArray],
                    resolved: program.expressionType(id)
                )
                didCall = true
            }
        }
        guard didCall else { throw fail("Lean JVM String format plan did not emit a call.", id) }
        return JVMIntrinsicResult(value: result)
    }
}
