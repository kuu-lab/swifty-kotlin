import RuntimeABI

private let runtimeFlowFactoryNames: Set<String> = [
    "kk_flow_create", "kk_channel_flow_create", "kk_callback_flow_create",
    "__kk_flow_zip", "__kk_flow_combine", "__kk_flow_merge",
    "__kk_flow_flat_map_concat", "__kk_flow_flat_map_merge", "__kk_flow_flat_map_latest",
]

private let runtimeFlowBorrowerNames: Set<String> = [
    "__kk_flow_retain", "__kk_flow_release", "kk_flow_collect", "__kk_flow_collectLatest",
    "__kk_flow_to_list", "__kk_flow_first", "__kk_flow_single", "kk_flow_emit",
    "__kk_flow_zip", "__kk_flow_combine", "__kk_flow_merge", "__kk_flow_flat_map_concat",
    "__kk_flow_flat_map_merge", "__kk_flow_flat_map_latest",
]

private let runtimeFlowTerminalNames: Set<String> = ["collect", "collectLatest", "toList", "first", "single", "collectCold"]

extension CoroutineLoweringPass {
    private enum FlowCallOwnership {
        case fresh
        case inferred(SymbolID)
        case borrowed
    }

    private func flowCallOwnership(
        _ symbol: SymbolID?,
        _ callee: InternedString,
        arguments: [KIRExprID],
        constantValue: (KIRExprID) -> Int64?,
        module: KIRModule,
        ctx: KIRContext
    ) -> FlowCallOwnership {
        let name = ctx.interner.resolve(callee)
        let linkName = symbol.flatMap { ctx.sema?.symbols.externalLinkName(for: $0) }
        if name == "kk_flow_emit" || linkName == "kk_flow_emit" {
            guard arguments.count == 3 else { return .borrowed }
            let tagExpr = arguments[2]
            let tag: Int64? = if case let .intLiteral(value)? = module.arena.expr(tagExpr) {
                value
            } else {
                constantValue(tagExpr)
            }
            // onCompletion is a runtime-only tag, not an owned compiler Flow factory.
            guard let tag, let operation = RuntimeFlowTag(rawValue: tag),
                  operation != .emit, operation != .onCompletion else {
                return .borrowed
            }
            return .fresh
        }
        if runtimeFlowFactoryNames.contains(name) || linkName.map(runtimeFlowFactoryNames.contains) == true
            || (name == "flow" && !FlowDeclarationAuthority.hasDeclaration(symbol, module: module, ctx: ctx)) {
            return .fresh
        }
        return symbol.map(FlowCallOwnership.inferred) ?? .borrowed
    }

    private func isFreshFlowCall(
        _ instruction: KIRInstruction,
        freshFunctions: Set<SymbolID>,
        constantValue: (KIRExprID) -> Int64?,
        module: KIRModule,
        ctx: KIRContext
    ) -> KIRExprID? {
        guard case let .call(symbol, callee, arguments, result?, _, _, _, _) = instruction else { return nil }
        switch flowCallOwnership(symbol, callee, arguments: arguments, constantValue: constantValue, module: module, ctx: ctx) {
        case .fresh: return result
        case let .inferred(symbol): return freshFunctions.contains(symbol) ? result : nil
        case .borrowed: return nil
        }
    }

    private func flowIntegerConstants(_ body: [KIRInstruction]) -> [KIRExprID: Int64] {
        var constants: [KIRExprID: Int64] = [:]
        var mutable: Set<KIRExprID> = []
        for instruction in body {
            if case let .constValue(result, .intLiteral(value)) = instruction {
                if let previous = constants[result], previous != value { mutable.insert(result) }
                constants[result] = value
            } else {
                mutable.formUnion(definedExprIDs(in: instruction))
            }
        }
        for value in mutable { constants.removeValue(forKey: value) }
        return constants
    }

    // Most bodies never need a recovered integer tag: only a Flow runtime
    // emit/operator call with a nonliteral tag can consult this analysis.
    // Keep the exact whole-body write scan, but perform it at most once and
    // only when that tag is actually queried.
    private func flowIntegerConstantLookup(_ body: [KIRInstruction]) -> (KIRExprID) -> Int64? {
        var constants: [KIRExprID: Int64]?
        return { [self] expression in
            if constants == nil {
                constants = flowIntegerConstants(body)
            }
            return constants?[expression]
        }
    }

    func freshFlowFunctions(module: KIRModule, ctx: KIRContext) -> Set<SymbolID> {
        let functions = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        guard !functions.isEmpty else { return [] }
        var functionsBySymbol: [SymbolID: KIRFunction] = [:]
        var callersBySymbol: [SymbolID: Set<SymbolID>] = [:]
        for function in functions {
            functionsBySymbol[function.symbol] = function
        }
        for function in functions {
            for instruction in function.body {
                guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction,
                      functionsBySymbol[symbol] != nil
                else { continue }
                callersBySymbol[symbol, default: []].insert(function.symbol)
            }
        }

        let symbols = Array(functionsBySymbol.keys)
        let indices = Dictionary(uniqueKeysWithValues: symbols.enumerated().map { ($1, UInt64($0)) })
        var words = [UInt64(symbols.count), UInt64(functions.count)]
        words.append(contentsOf: functions.map { indices[$0.symbol]! })
        for symbol in symbols {
            let callers = callersBySymbol[symbol, default: []]
            words.append(UInt64(callers.count))
            words.append(contentsOf: callers.map { indices[$0]! })
            appendFreshFlowFacts(
                for: functionsBySymbol[symbol]!, indices: indices, module: module, ctx: ctx, to: &words
            )
        }
        guard let result = LeanParser.runScan(FreshFlowOwnershipInput(words: words)),
              result.valid == 1,
              result.functions.allSatisfy({ $0 < UInt64(symbols.count) })
        else {
            preconditionFailure("Lean fresh Flow ownership inference is unavailable")
        }
        return Set(result.functions.map { symbols[Int($0)] })
    }

    private func appendFreshFlowFacts(
        for function: KIRFunction,
        indices: [SymbolID: UInt64],
        module: KIRModule,
        ctx: KIRContext,
        to words: inout [UInt64]
    ) {
        var values: [KIRExprID: UInt64] = [:]
        func valueIndex(_ expression: KIRExprID) -> UInt64 {
            if let index = values[expression] { return index }
            let index = UInt64(values.count)
            values[expression] = index
            return index
        }

        let header = words.count
        words.append(contentsOf: [0, 0])
        let constantValue = flowIntegerConstantLookup(function.body)
        for instruction in function.body {
            switch instruction {
            case let .call(symbol, callee, arguments, result, _, _, _, _):
                if let result {
                    let value = valueIndex(result)
                    switch flowCallOwnership(
                        symbol, callee, arguments: arguments, constantValue: constantValue, module: module, ctx: ctx
                    ) {
                    case .fresh:
                        words.append(contentsOf: [0, value])
                    case let .inferred(callee) where indices[callee] != nil:
                        words.append(contentsOf: [1, value, indices[callee]!])
                    default:
                        words.append(contentsOf: [2, value])
                    }
                }
                for argument in escapingFlowArguments(symbol, callee, arguments, module: module, ctx: ctx) {
                    words.append(contentsOf: [6, valueIndex(argument)])
                }
            case let .constValue(value, _), let .loadGlobal(value, _):
                words.append(contentsOf: [2, valueIndex(value)])
            case let .copy(from, to):
                words.append(contentsOf: [3, valueIndex(from), valueIndex(to)])
            case let .returnValue(value):
                words.append(contentsOf: [4, valueIndex(value)])
            case .returnUnit, .returnIfEqual, .nonLocalReturn:
                words.append(5)
            case let .storeGlobal(value, _):
                words.append(contentsOf: [6, valueIndex(value)])
            case let .virtualCall(symbol, callee, receiver, arguments, _, _, _, _):
                if !isFlowBorrowingCall(symbol, callee, module: module, ctx: ctx) {
                    words.append(contentsOf: [6, valueIndex(receiver)])
                    for argument in arguments {
                        words.append(contentsOf: [6, valueIndex(argument)])
                    }
                }
            default:
                break
            }
        }
        words[header] = UInt64(values.count)
        words[header + 1] = UInt64(words.count - header - 2)
    }

    private func isFlowBorrowingCall(
        _ symbol: SymbolID?, _ callee: InternedString, module: KIRModule, ctx: KIRContext
    ) -> Bool {
        let name = ctx.interner.resolve(callee)
        if runtimeFlowBorrowerNames.contains(name) { return true }
        guard runtimeFlowTerminalNames.contains(name) else { return false }
        if !FlowDeclarationAuthority.hasDeclaration(symbol, module: module, ctx: ctx) { return true }
        guard let symbol, let info = ctx.sema?.symbols.symbol(symbol) else { return false }
        return info.fqName.starts(with: KnownCompilerNames(interner: ctx.interner).kotlinxCoroutinesFlowPackageFQName)
    }

    private func escapingFlowArguments(
        _ symbol: SymbolID?, _ callee: InternedString, _ arguments: [KIRExprID], module: KIRModule, ctx: KIRContext
    ) -> Set<KIRExprID> {
        guard isFlowBorrowingCall(symbol, callee, module: module, ctx: ctx) else { return Set(arguments) }
        if ctx.interner.resolve(callee) == "kk_flow_emit"
            || symbol.flatMap({ ctx.sema?.symbols.externalLinkName(for: $0) }) == "kk_flow_emit" {
            return Set(arguments.dropFirst())
        }
        return []
    }

    private func flowAliasFamilies(
        roots: Set<KIRExprID>,
        instructions: [KIRInstruction]
    ) -> [KIRExprID: Set<KIRExprID>]? {
        let copyPairs = instructions.compactMap { instruction -> (KIRExprID, KIRExprID)? in
            guard case let .copy(from, to) = instruction else { return nil }
            return (from, to)
        }
        var expressionSet = roots
        for (from, to) in copyPairs {
            expressionSet.insert(from)
            expressionSet.insert(to)
        }
        let expressions = expressionSet.sorted { $0.rawValue < $1.rawValue }
        guard !expressions.isEmpty else { return nil }
        let expressionIndex = Dictionary(uniqueKeysWithValues: expressions.enumerated().map { ($0.element, $0.offset) })
        var successors = Array(repeating: Set<Int>(), count: expressions.count)
        for (from, to) in copyPairs {
            guard let source = expressionIndex[from], let target = expressionIndex[to] else { return nil }
            successors[source].insert(target)
            successors[target].insert(source)
        }
        var families: [KIRExprID: Set<KIRExprID>] = [:]
        for root in roots.sorted(by: { $0.rawValue < $1.rawValue }) where families[root] == nil {
            guard let rootIndex = expressionIndex[root] else { return nil }
            let rootedOrder = [rootIndex] + expressions.indices.filter { $0 != rootIndex }
            var rootedIndexByExpression = Array(repeating: 0, count: expressions.count)
            for (index, expression) in rootedOrder.enumerated() {
                rootedIndexByExpression[expression] = index
            }
            let graph = rootedOrder.map { expression in
                successors[expression].map { rootedIndexByExpression[$0] }.sorted()
            }
            let reachable = requireLeanResult(LeanParser.reachableGraphNodeOrder(graph))
            let family = Set(reachable.map { expressions[rootedOrder[$0]] })
            // Copy edges are symmetric. Every root in this reachable set has
            // exactly the same family, regardless of the rooted permutation.
            for aliasRoot in family where roots.contains(aliasRoot) {
                families[aliasRoot] = family
            }
        }
        return families
    }

    private func eligibleFlowRoots(
        roots: [KIRExprID],
        aliases: [KIRExprID: Set<KIRExprID>],
        escaped: Set<KIRExprID>,
        liveOutSites: [(root: KIRExprID, values: Set<KIRExprID>)]
    ) -> Set<KIRExprID>? {
        guard !roots.isEmpty else { return [] }
        var expressionSet = Set(roots)
        for family in aliases.values {
            expressionSet.formUnion(family)
        }
        expressionSet.formUnion(escaped)
        for site in liveOutSites {
            expressionSet.formUnion(site.values)
        }
        let expressions = expressionSet.sorted { $0.rawValue < $1.rawValue }
        let expressionIndex = Dictionary(uniqueKeysWithValues: expressions.enumerated().map { ($0.element, $0.offset) })
        let rootIndex = Dictionary(uniqueKeysWithValues: roots.enumerated().map { ($0.element, $0.offset) })
        guard let expressionCount = UInt64(exactly: expressions.count),
              let familyCount = UInt64(exactly: roots.count),
              let escapedCount = UInt64(exactly: escaped.count),
              let siteCount = UInt64(exactly: liveOutSites.count)
        else { return nil }
        var input: [UInt64] = [expressionCount, familyCount, escapedCount, siteCount]
        func appendExpression(_ expression: KIRExprID) -> Bool {
            guard let index = expressionIndex[expression], let word = UInt64(exactly: index) else { return false }
            input.append(word)
            return true
        }
        for root in roots {
            guard let family = aliases[root], family.contains(root),
                  appendExpression(root), let familyCount = UInt64(exactly: family.count)
            else { return nil }
            input.append(familyCount)
            for alias in family.sorted(by: { $0.rawValue < $1.rawValue }) {
                guard appendExpression(alias) else { return nil }
            }
        }
        for expression in escaped.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard appendExpression(expression) else { return nil }
        }
        for site in liveOutSites {
            guard let index = rootIndex[site.root], let familyIndex = UInt64(exactly: index),
                  let valueCount = UInt64(exactly: site.values.count)
            else { return nil }
            input.append(familyIndex)
            input.append(valueCount)
            for value in site.values.sorted(by: { $0.rawValue < $1.rawValue }) {
                guard appendExpression(value) else { return nil }
            }
        }
        guard let result = LeanParser.runScan(FlowOwnershipPlanInput(values: input)), result.valid != 0,
              let eligible = Self.decodeEligibleFlowRoots(result.eligibleRoots, roots: roots)
        else {
            preconditionFailure("The bundled Lean library did not return a valid flow ownership plan. Rebuild it with Scripts/build_lean.sh.")
        }
        return eligible
    }

    private static func decodeEligibleFlowRoots(_ positions: [UInt64], roots: [KIRExprID]) -> Set<KIRExprID>? {
        var eligible: Set<KIRExprID> = []
        for position in positions {
            guard let index = Int(exactly: position), roots.indices.contains(index),
                  eligible.insert(roots[index]).inserted
            else { return nil }
        }
        return eligible
    }

    func cleanUpOwnedFlows(
        _ body: KIRLoweringEmitContext,
        module: KIRModule,
        ctx: KIRContext,
        freshFunctions: Set<SymbolID>
    ) -> KIRLoweringEmitContext {
        let constantValue = flowIntegerConstantLookup(body.instructions)
        let roots = Set(body.instructions.compactMap {
            isFreshFlowCall($0, freshFunctions: freshFunctions, constantValue: constantValue, module: module, ctx: ctx)
        })
        guard !roots.isEmpty else { return body }
        guard let aliases = flowAliasFamilies(roots: roots, instructions: body.instructions) else { return body }
        let allAliases = aliases.values.reduce(into: Set<KIRExprID>()) { $0.formUnion($1) }
        let retain = ctx.interner.intern("__kk_flow_retain")
        let release = ctx.interner.intern("__kk_flow_release")
        // Calls that hand a suspend block to a coroutine which may run after
        // this scope ends — possibly on another thread (`produce`/`actor`/
        // `launch`/`async` and their runtime bridges). The block's captures
        // are marshalled by the launcher rewrite later, so nothing in this
        // body references a captured flow handle as a call argument yet;
        // without counting captures here a captured owned flow would be
        // released at its last lexical use while the launched block still
        // needs it.
        let asyncBoundaryCallees: Set<InternedString> = Set([
            "produce", "actor", "launch", "async",
            "__kk_produce_launch", "kk_produce", "kk_kxmini_produce_with_cont",
            "kk_coroutine_scope_launch", "kk_coroutine_scope_async",
            "__kk_coroutine_scope_launch_context",
            "channelFlow", "callbackFlow",
            "kk_channel_flow_create", "kk_callback_flow_create",
        ].map { ctx.interner.intern($0) })
        func capturedArguments(of expressions: [KIRExprID]) -> Set<KIRExprID> {
            var captured: Set<KIRExprID> = []
            var worklist = expressions
            while let expr = worklist.popLast() {
                let captures = module.arena.callableValueInfo(for: expr)?.captureArguments
                    ?? (module.arena.expr(expr).flatMap { exprValue -> SymbolID? in
                        guard case let .symbolRef(symbol) = exprValue else { return nil }
                        return symbol
                    }.flatMap { module.arena.lambdaCaptureArgsBySymbol[$0] })
                    ?? []
                for capture in captures where captured.insert(capture).inserted {
                    worklist.append(capture)
                }
            }
            return captured
        }
        var escaped: Set<KIRExprID> = []
        for instruction in body.instructions {
            var escaping: Set<KIRExprID>
            switch instruction {
            case .copy, .jump, .label, .jumpIfEqual, .jumpIfNotNull, .nop, .beginBlock, .endBlock,
                 .beginFinallyGuard, .endFinallyGuard:
                escaping = []
            case let .call(symbol, callee, arguments, _, _, _, _, _):
                escaping = escapingFlowArguments(symbol, callee, arguments, module: module, ctx: ctx)
                if asyncBoundaryCallees.contains(callee) {
                    escaping.formUnion(capturedArguments(of: arguments))
                }
            case let .virtualCall(symbol, callee, receiver, arguments, _, _, _, _):
                escaping = isFlowBorrowingCall(symbol, callee, module: module, ctx: ctx) ? [] : Set([receiver] + arguments)
                if asyncBoundaryCallees.contains(callee) {
                    escaping.formUnion(capturedArguments(of: [receiver] + arguments))
                }
            case let .storeGlobal(value, _), let .returnValue(value), let .rethrow(value): escaping = [value]
            case let .nonLocalReturn(value, _): escaping = Set(value.map { [$0] } ?? [])
            case let .unary(_, operand, _), let .nullAssert(operand, _): escaping = [operand]
            case let .binary(_, lhs, rhs, _), let .returnIfEqual(lhs, rhs): escaping = [lhs, rhs]
            default: escaping = []
            }
            escaped.formUnion(escaping.intersection(allAliases))
        }
        let instructions = body.instructions.enumerated().filter { _, instruction in
            if case let .call(_, callee, args, _, _, _, _, _) = instruction,
               callee == release, args.first.map(allAliases.contains) == true { return false }
            return true
        }
        let liveOut = computeLiveOutByInstruction(
            instructions.map(\.element),
            arena: module.arena
        )
        let rootsInOrder = roots.sorted { $0.rawValue < $1.rawValue }
        let liveOutSites = instructions.enumerated().compactMap { position, indexed -> (root: KIRExprID, values: Set<KIRExprID>)? in
            guard let root = isFreshFlowCall(indexed.element, freshFunctions: freshFunctions, constantValue: constantValue, module: module, ctx: ctx)
            else { return nil }
            return (root, (liveOut[position] ?? []).intersection(allAliases))
        }
        guard let eligible = eligibleFlowRoots(
            roots: rootsInOrder,
            aliases: aliases,
            escaped: escaped,
            liveOutSites: liveOutSites
        ) else { return body }
        let ownedRoots = rootsInOrder.filter(eligible.contains)
        guard !ownedRoots.isEmpty else {
            var result = KIRLoweringEmitContext()
            for (index, instruction) in instructions {
                result.currentSourceRange = body.instructionLocations[index]
                result.append(instruction)
            }
            return result
        }
        let null = module.arena.appendTemporary(type: ctx.sema?.types.nullableAnyType ?? .invalid)
        let slots = Dictionary(uniqueKeysWithValues: ownedRoots.map { root in
            let type = module.arena.exprType(root).flatMap { ctx.sema?.types.makeNullable($0) }
                ?? ctx.sema?.types.nullableAnyType ?? .invalid
            return (root, module.arena.appendTemporary(type: type))
        })
        var nextLabel = (body.instructions.compactMap { instruction -> Int32? in
            if case let .label(label) = instruction { return label }
            return nil
        }.max() ?? -1) + 1
        var result = KIRLoweringEmitContext()
        result.append(.constValue(result: null, value: .null))
        for root in ownedRoots { result.append(.copy(from: null, to: slots[root]!)) }
        let exceptionalExit = nextLabel
        nextLabel += 1
        var implicitThrown: KIRExprID?
        let nonThrowing = ABILoweringPass().nonThrowingCallees(interner: ctx.interner)
        func needsExplicitFailure(_ symbol: SymbolID?, _ callee: InternedString) -> Bool {
            let link = symbol.flatMap { ctx.sema?.symbols.externalLinkName(for: $0) }.map(ctx.interner.intern)
            return !nonThrowing.contains(link ?? callee)
        }
        func explicitFailure(_ instruction: KIRInstruction) -> (KIRInstruction, KIRExprID?) {
            switch instruction {
            case let .call(symbol, callee, arguments, value, canThrow, nil, isSuper, qualifiedSuper)
                where needsExplicitFailure(symbol, callee):
                let thrown = implicitThrown ?? module.arena.appendTemporary(type: ctx.sema?.types.nullableAnyType ?? .invalid)
                implicitThrown = thrown
                return (.call(symbol: symbol, callee: callee, arguments: arguments, result: value,
                              canThrow: canThrow, thrownResult: thrown, isSuperCall: isSuper,
                              qualifiedSuperType: qualifiedSuper), thrown)
            case let .virtualCall(symbol, callee, receiver, arguments, value, canThrow, nil, dispatch)
                where needsExplicitFailure(symbol, callee):
                let thrown = implicitThrown ?? module.arena.appendTemporary(type: ctx.sema?.types.nullableAnyType ?? .invalid)
                implicitThrown = thrown
                return (.virtualCall(symbol: symbol, callee: callee, receiver: receiver, arguments: arguments,
                                     result: value, canThrow: canThrow, thrownResult: thrown, dispatch: dispatch), thrown)
            default: return (instruction, nil)
            }
        }
        func cleanUp(_ root: KIRExprID) {
            let skip = nextLabel
            nextLabel += 1
            let slot = slots[root]!
            result.append(.jumpIfEqual(lhs: slot, rhs: null, target: skip))
            result.append(.call(callee: release, arguments: [slot], result: nil, canThrow: false))
            result.append(.copy(from: null, to: slot))
            result.append(.label(skip))
        }
        var deferredFailure: KIRExprID?
        for (position, indexed) in instructions.enumerated() {
            let (index, instruction) = indexed
            result.currentSourceRange = body.instructionLocations[index]
            switch instruction {
            case .returnUnit, .returnValue, .rethrow, .nonLocalReturn:
                for root in ownedRoots { cleanUp(root) }
            case let .returnIfEqual(lhs, rhs):
                let returning = nextLabel
                let continuing = nextLabel + 1
                nextLabel += 2
                result.append(.jumpIfEqual(lhs: lhs, rhs: rhs, target: returning))
                result.append(.jump(continuing))
                result.append(.label(returning))
                for root in ownedRoots { cleanUp(root) }
                result.append(.returnValue(lhs))
                result.append(.label(continuing))
                continue
            default: break
            }
            let (emittedInstruction, failure) = explicitFailure(instruction)
            if let root = isFreshFlowCall(instruction, freshFunctions: freshFunctions, constantValue: constantValue, module: module, ctx: ctx), slots[root] != nil {
                cleanUp(root)
                result.append(emittedInstruction)
                if let failure { result.append(.jumpIfNotNull(value: failure, target: exceptionalExit)) }
                if case let .call(_, _, _, _, _, thrown?, _, _) = emittedInstruction {
                    let failed = nextLabel
                    nextLabel += 1
                    result.append(.jumpIfNotNull(value: thrown, target: failed))
                    result.append(.copy(from: root, to: slots[root]!))
                    result.append(.label(failed))
                } else {
                    result.append(.copy(from: root, to: slots[root]!))
                }
            } else {
                result.append(emittedInstruction)
                if let deferred = deferredFailure {
                    result.append(.jumpIfNotNull(value: deferred, target: exceptionalExit))
                    deferredFailure = nil
                }
                if let failure {
                    if position + 1 < instructions.count,
                       case .call(_, release, _, _, _, _, _, _) = instructions[position + 1].element {
                        deferredFailure = failure
                    } else {
                        result.append(.jumpIfNotNull(value: failure, target: exceptionalExit))
                    }
                }
            }
            switch instruction {
            case .call(_, retain, _, _, _, _, _, _), .jump, .jumpIfEqual, .jumpIfNotNull,
                 .label, .returnUnit, .returnValue, .rethrow, .returnIfEqual, .nonLocalReturn:
                continue
            default: break
            }
            var cachedUses: Set<KIRExprID>? = nil
            var cachedDefs: Set<KIRExprID>? = nil
            for root in ownedRoots where aliases[root]!.isDisjoint(with: liveOut[position] ?? []) {
                let uses = cachedUses ?? usedExprIDs(in: instruction)
                cachedUses = uses
                if !uses.isDisjoint(with: aliases[root]!) {
                    cleanUp(root)
                } else {
                    let defs = cachedDefs ?? definedExprIDs(in: instruction)
                    cachedDefs = defs
                    if defs.contains(root) {
                        cleanUp(root)
                    }
                }
            }
        }
        for root in ownedRoots { cleanUp(root) }
        if let implicitThrown {
            let done = nextLabel
            nextLabel += 1
            result.append(.jump(done))
            result.append(.label(exceptionalExit))
            for root in ownedRoots { cleanUp(root) }
            result.append(.rethrow(value: implicitThrown))
            result.append(.label(done))
        }
        return result
    }
}
