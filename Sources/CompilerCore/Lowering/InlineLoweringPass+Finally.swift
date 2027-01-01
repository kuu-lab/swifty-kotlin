extension InlineLoweringPass {
    private struct ReturnScope {
        let value: KIRExprID
        let target: Int32
        let function: KIRReturnTarget?
    }

    private struct ReturnRoute {
        let destination: KIRExprID?
        let value: KIRExprID
    }

    private struct ReturnRoutes {
        var ordered: [ReturnRoute] = []
        var indexByDestination: [KIRExprID?: Int] = [:]

        mutating func append(_ route: ReturnRoute) {
            indexByDestination[route.destination] = ordered.count
            ordered.append(route)
        }
    }

    func resolveNonLocalReturnScopes(
        _ body: [KIRInstruction], locations: [SourceRange?],
        arena: KIRArena, unitType: TypeID?, returnType: TypeID? = nil,
        bareReturnValue: KIRExprID? = nil
    ) -> (body: [KIRInstruction], locations: [SourceRange?]) {
        // No return/cleanup marker: the two routing passes and the label scan
        // would only copy every instruction. Preserve location padding/truncation
        // from KIRLoweringEmitContext even for direct callers with uneven arrays.
        if !body.contains(where: { instruction in
            switch instruction {
            case .beginNonLocalReturnScope, .endNonLocalReturnScope,
                 .beginFinallyCleanup, .endFinallyCleanup,
                 .nonLocalReturn, .resumeNonLocalReturn:
                return true
            default:
                return false
            }
        }) {
            if locations.count == body.count { return (body, locations) }
            if locations.count > body.count {
                return (body, Array(locations.prefix(body.count)))
            }
            return (body, locations + Array(repeating: nil, count: body.count - locations.count))
        }

        var scopes: [ReturnScope] = []
        var suspended: [[(Int, ReturnScope)]] = []
        var routes: [KIRExprID: ReturnRoutes] = [:]
        var discriminators: [KIRExprID: KIRExprID] = [:]
        var labels = InlineLabelAllocator(callerBody: body)

        func updateScopes(_ instruction: KIRInstruction) {
            switch instruction {
            case let .beginNonLocalReturnScope(value, target, function):
                scopes.append(ReturnScope(value: value, target: target, function: function))
            case .endNonLocalReturnScope:
                _ = scopes.popLast()
            case let .beginFinallyCleanup(skipping):
                guard skipping > 0 else {
                    // Preserve the original suffix precondition for negative counts.
                    let indices = [Int]().suffix(skipping)
                    suspended.append(indices.map { ($0, scopes[$0]) })
                    return
                }
                var removed: [(Int, ReturnScope)] = []
                for index in scopes.indices.reversed() {
                    let scope = scopes[index]
                    guard scope.function == nil else { continue }
                    removed.append((index, scope))
                    if removed.count == skipping { break }
                }
                removed.reverse()
                suspended.append(removed)
                for (index, _) in removed.reversed() { scopes.remove(at: index) }
            case .endFinallyCleanup:
                for (index, scope) in suspended.popLast() ?? [] { scopes.insert(scope, at: index) }
            default:
                break
            }
        }

        func destination(for target: KIRReturnTarget?) -> KIRExprID? {
            guard let target else { return nil }
            return scopes.last { $0.function == target }?.value
        }

        func cleanupScopes(to destination: KIRExprID?) -> [ReturnScope] {
            let start = destination.flatMap { dest in scopes.lastIndex { $0.value == dest } }.map { $0 + 1 } ?? 0
            let indices = LeanFinallyCleanupPlanner.authoritativeCleanupIndices(
                scopeIsFunction: scopes.map { $0.function != nil },
                destinationPosition: start
            )
            return indices.map { scopes[$0] }
        }

        for instruction in body {
            updateScopes(instruction)
            guard case let .nonLocalReturn(value, target) = instruction else { continue }
            let dest = destination(for: target)
            let type = dest == nil
                ? returnType ?? value.flatMap(arena.exprType) ?? unitType
                : dest.flatMap(arena.exprType) ?? value.flatMap(arena.exprType)
            for scope in cleanupScopes(to: dest) {
                guard routes[scope.value]?.indexByDestination[dest] == nil else { continue }
                let slot = routes[scope.value] == nil ? scope.value : arena.appendTemporary(type: type)
                if let type { arena.setExprType(type, for: slot) }
                routes[scope.value, default: ReturnRoutes()].append(ReturnRoute(destination: dest, value: slot))
            }
        }
        for (slot, choices) in routes where choices.ordered.count > 1 {
            discriminators[slot] = arena.appendTemporary(type: nil)
        }
        scopes.removeAll()
        suspended.removeAll()
        var output = KIRLoweringEmitContext()

        func emitReturn(_ value: KIRExprID?, to destination: KIRExprID?) {
            let returned = value ?? bareReturnValue
            if let cleanup = cleanupScopes(to: destination).last,
               let choices = routes[cleanup.value],
               let index = choices.indexByDestination[destination] {
                let route = choices.ordered[index]
                let payload = returned ?? arena.appendExpr(.unit, type: unitType)
                output.append(.copy(from: payload, to: route.value))
                if let discriminator = discriminators[cleanup.value] {
                    output.append(.constValue(result: discriminator, value: .intLiteral(Int64(index))))
                }
                output.append(.jump(cleanup.target))
            } else if let destination, let scope = scopes.last(where: { $0.value == destination }) {
                let payload = returned ?? arena.appendExpr(.unit, type: unitType)
                output.append(.copy(from: payload, to: scope.value))
                output.append(.jump(scope.target))
            } else if let returned {
                output.append(.returnValue(returned))
            } else {
                output.append(.returnUnit)
            }
        }

        for (index, instruction) in body.enumerated() {
            output.currentSourceRange = index < locations.count ? locations[index] : nil
            updateScopes(instruction)
            switch instruction {
            case .beginNonLocalReturnScope, .endNonLocalReturnScope, .beginFinallyCleanup, .endFinallyCleanup:
                break
            case let .nonLocalReturn(value, target):
                emitReturn(value, to: destination(for: target))
            case let .resumeNonLocalReturn(slot):
                guard let choices = routes[slot]?.ordered, let first = choices.first else { continue }
                if let discriminator = discriminators[slot] {
                    let branchLabels = choices.map { _ in labels.allocateCallerLabel() }
                    for choiceIndex in choices.indices.dropLast() {
                        let tag = arena.appendTemporary(type: nil)
                        output.append(.constValue(result: tag, value: .intLiteral(Int64(choiceIndex))))
                        output.append(.jumpIfEqual(lhs: discriminator, rhs: tag, target: branchLabels[choiceIndex]))
                    }
                    output.append(.jump(branchLabels[choices.count - 1]))
                    for (choice, label) in zip(choices, branchLabels) {
                        output.append(.label(label))
                        emitReturn(choice.value, to: choice.destination)
                    }
                } else {
                    emitReturn(first.value, to: first.destination)
                }
            default:
                output.append(instruction)
            }
        }
        return (output.instructions, output.instructionLocations)
    }
}
