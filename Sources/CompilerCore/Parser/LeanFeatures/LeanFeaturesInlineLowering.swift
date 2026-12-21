import Foundation

// MARK: - InlineSupport

extension LeanParser {
    /// Runs the Lean inline accessor scan.
    /// Input words: `[count, sibling, tokenClass...]`; returns the 1-based
    /// accessor index or 0 when none exists.
    static func inlineAccessorScan(_ input: [UInt64]) -> Int? {
        guard input.count >= 2 else { return nil }
        guard let result = runScan(InlineAccessorScanInput(
            tokens: Array(input.dropFirst(2)),
            sibling: input[1] == 0 ? 0 : 1
        )) else { return nil }
        return Int(result.position)
    }
}

extension LeanParser {
    /// Runs the Lean inline control-flow body scan.
    /// Input words: `[count, flags, word...]`; returns the consumed count.
    static func inlineBodyScan(_ input: [UInt64]) -> UInt64? {
        guard input.count >= 2 else { return nil }
        return runScan(InlineBodyScanInput(
            words: Array(input.dropFirst(2)),
            flags: input[1]
        ))?.consumed
    }
}

struct InlineCalleeInstructionFactsResult {
    let inlineReturnCount: Int
    let hasValueReturn: Bool
    let hasReturnIfEqual: Bool
    let bodyOwnsNonLocalReturn: Bool
    let mergeSlotExprs: Set<KIRExprID>
}

extension LeanParser {
    private enum Event: UInt64 {
        case mergeWrite = 0
        case returnUnit = 1
        case returnValue = 2
        case returnIfEqual = 3
        case nonLocalReturn = 4
    }

    private static let inlineCalleeInstructionFactsEntry = featureSymbol(
        "kswiftk_lean_batch_inline_callee_instruction_facts", as: LeanBatchCall.EntryPoint.self
    )

    static func inlineCalleeInstructionFacts(in function: KIRFunction) -> InlineCalleeInstructionFactsResult? {
        var events: [UInt64] = []
        events.reserveCapacity(function.body.count * 3)

        func expressionWord(_ expr: KIRExprID) -> UInt64 {
            UInt64(UInt32(bitPattern: expr.rawValue))
        }

        func symbolWord(_ symbol: SymbolID) -> UInt64 {
            UInt64(UInt32(bitPattern: symbol.rawValue))
        }

        func append(_ event: Event, _ first: UInt64 = 0, _ second: UInt64 = 0) {
            events.append(event.rawValue)
            events.append(first)
            events.append(second)
        }

        for instruction in function.body {
            switch instruction {
            case let .copy(_, to):
                append(.mergeWrite, expressionWord(to))
            case let .call(_, _, _, result, _, _, _, _),
                 let .virtualCall(_, _, _, _, result, _, _, _):
                if let result { append(.mergeWrite, expressionWord(result)) }
            case let .binary(_, _, _, result), let .unary(_, _, result),
                 let .constValue(result, _), let .nullAssert(_, result),
                 let .loadGlobal(result, _):
                append(.mergeWrite, expressionWord(result))
            case .returnUnit:
                append(.returnUnit)
            case .returnValue:
                append(.returnValue)
            case .returnIfEqual:
                append(.returnIfEqual)
            case let .nonLocalReturn(_, target):
                switch target {
                case let .some(.function(symbol)):
                    append(.nonLocalReturn, 1, symbolWord(symbol))
                case .some(.importedFunction):
                    append(.nonLocalReturn, 2)
                case nil:
                    append(.nonLocalReturn)
                }
            default:
                break
            }
        }

        let eventCount = events.count / 3
        var input: [UInt64] = [symbolWord(function.symbol), UInt64(eventCount)]
        input.append(contentsOf: events)
        let result = LeanBatchCall.invoke(
            inlineCalleeInstructionFactsEntry,
            input: input,
            outputCapacity: eventCount + 5
        )
        guard case let .success(words) = result,
              words.count >= 5,
              let inlineReturnCount = Int(exactly: words[0]),
              words[1] <= 1,
              words[2] <= 1,
              words[3] <= 1,
              let mergeSlotCount = Int(exactly: words[4]),
              mergeSlotCount <= eventCount,
              words.count == 5 + mergeSlotCount
        else {
            return nil
        }

        var mergeSlotExprs: Set<KIRExprID> = []
        mergeSlotExprs.reserveCapacity(mergeSlotCount)
        for word in words.dropFirst(5) {
            guard let rawValue = UInt32(exactly: word) else { return nil }
            mergeSlotExprs.insert(KIRExprID(rawValue: Int32(bitPattern: rawValue)))
        }
        return InlineCalleeInstructionFactsResult(
            inlineReturnCount: inlineReturnCount,
            hasValueReturn: words[1] == 1,
            hasReturnIfEqual: words[2] == 1,
            bodyOwnsNonLocalReturn: words[3] == 1,
            mergeSlotExprs: mergeSlotExprs
        )
    }
}

extension LeanParser {
    enum InlineCopyTargetTypeDecision: Equatable {
        case keep
        case setTargetType
        case rebindTarget
    }

    static func inlineCopyTargetTypeUpdate(
        isUnitPlaceholder: Bool,
        sourceIsUnit: Bool,
        sourceMatchesInlineReturn: Bool,
        targetHasExpression: Bool,
        targetHasType: Bool,
        targetTypeMatchesSource: Bool
    ) -> InlineCopyTargetTypeDecision? {
        let row = InlineCopyTargetTypeUpdateFFIInput(
            isUnitPlaceholder: isUnitPlaceholder,
            sourceIsUnit: sourceIsUnit,
            sourceMatchesInlineReturn: sourceMatchesInlineReturn,
            targetHasExpression: targetHasExpression,
            targetHasType: targetHasType,
            targetTypeMatchesSource: targetTypeMatchesSource
        )
        guard let result = try? wordTransport?.call(row) else { return nil }
        switch result.decision {
        case 0: return .keep
        case 1: return .setTargetType
        case 2: return .rebindTarget
        default: return nil
        }
    }
}

extension LeanParser {
    /// Resolves one KIR expression alias through the Lean finite functional-graph
    /// walker. Swift compacts the arbitrary signed expression IDs to contiguous
    /// node indexes; `nodeCount` is the terminal sentinel in the FFI stream.
    static func inlineExprAliasResolve(of expr: KIRExprID, aliases: [KIRExprID: KIRExprID]) -> KIRExprID? {

        var nodeSet = Set<KIRExprID>()
        nodeSet.insert(expr)
        for (source, target) in aliases {
            nodeSet.insert(source)
            nodeSet.insert(target)
        }
        let nodes = nodeSet.sorted { $0.rawValue < $1.rawValue }
        var indexes: [KIRExprID: Int] = [:]
        indexes.reserveCapacity(nodes.count)
        for (index, node) in nodes.enumerated() {
            indexes[node] = index
        }
        guard let start = indexes[expr] else { return nil }

        var input: [UInt64] = [UInt64(nodes.count), UInt64(start)]
        input.reserveCapacity(nodes.count + 2)
        for node in nodes {
            if let target = aliases[node], let targetIndex = indexes[target] {
                input.append(UInt64(targetIndex))
            } else {
                input.append(UInt64(nodes.count))
            }
        }

        guard let result = runScan(
            InlineExprAliasResolutionInput(words: input),
            capacityBoost: 4
        ), result.valid != 0, result.resolved < UInt64(nodes.count) else { return nil }
        return nodes[Int(result.resolved)]
    }
}

extension LeanParser {
    static func inlineMandatoryExpansion(
        hasKnownSymbol: Bool,
        knownSymbolIsBodyless: Bool,
        declaredNameExists: Bool,
        declaredNameMatches: Bool,
        externalNameMatches: Bool,
        candidateCount: Int,
        uniqueCandidateIsBodyless: Bool
    ) -> Bool? {
        guard candidateCount >= 0 else { return nil }
        guard let result = runWordBatch([InlineMandatoryExpansionInput(
            hasKnown: hasKnownSymbol ? 1 : 0,
            knownBodyless: knownSymbolIsBodyless ? 1 : 0,
            declaredExists: declaredNameExists ? 1 : 0,
            declaredMatches: declaredNameMatches ? 1 : 0,
            externalMatches: externalNameMatches ? 1 : 0,
            candidateCount: UInt64(candidateCount),
            uniqueCandidateBodyless: uniqueCandidateIsBodyless ? 1 : 0
        )])?.first, result.valid != 0, result.result <= 1 else { return nil }
        return result.result == 1
    }
}

package enum InlineMetadataDependencyNode {
    case symbol(SymbolID)
    case type(TypeID)

    fileprivate init(word: UInt64) {
        let rawValue = Int32(bitPattern: UInt32(truncatingIfNeeded: word >> 1))
        self = word & 1 == 0 ? .symbol(SymbolID(rawValue: rawValue)) : .type(TypeID(rawValue: rawValue))
    }

    fileprivate var word: UInt64 {
        switch self {
        case let .symbol(symbol): UInt64(UInt32(bitPattern: symbol.rawValue)) << 1
        case let .type(type): (UInt64(UInt32(bitPattern: type.rawValue)) << 1) | 1
        }
    }
}

private final class InlineMetadataDependencyQuery {
    let dependencies: (InlineMetadataDependencyNode) -> [InlineMetadataDependencyNode]
    var row: [InlineMetadataDependencyNode] = []
    var required: Set<SymbolID> = []

    init(dependencies: @escaping (InlineMetadataDependencyNode) -> [InlineMetadataDependencyNode]) {
        self.dependencies = dependencies
    }
}

extension LeanParser {
    private typealias LoadRow = @convention(c) (UnsafeMutableRawPointer, UInt64) -> Int
    private typealias ReadEdge = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias EmitSymbol = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void
    private typealias InlineMetadataClosure = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutableRawPointer, LoadRow, ReadEdge, EmitSymbol
    ) -> Int32

    private static let inlineMetadataClosureEntry = featureSymbol(
        "kswiftk_lean_inline_metadata_dependencies", as: InlineMetadataClosure.self
    )

    fileprivate static func inlineMetadataDependencies(
        roots: [SymbolID],
        dependencies: @escaping (InlineMetadataDependencyNode) -> [InlineMetadataDependencyNode]
    ) -> Set<SymbolID>? {
        guard !roots.isEmpty else { return [] }
        guard let entry = inlineMetadataClosureEntry else { return nil }
        let query = InlineMetadataDependencyQuery(dependencies: dependencies)
        let input = roots.map { InlineMetadataDependencyNode.symbol($0).word }
        let status = input.withUnsafeBufferPointer { buffer in
            entry(buffer.baseAddress!, buffer.count, Unmanaged.passUnretained(query).toOpaque(), { context, word in
                let query = Unmanaged<InlineMetadataDependencyQuery>.fromOpaque(context).takeUnretainedValue()
                query.row = query.dependencies(InlineMetadataDependencyNode(word: word))
                return query.row.count
            }, { context, index in
                let query = Unmanaged<InlineMetadataDependencyQuery>.fromOpaque(context).takeUnretainedValue()
                return query.row[index].word
            }, { context, symbol in
                let query = Unmanaged<InlineMetadataDependencyQuery>.fromOpaque(context).takeUnretainedValue()
                query.required.insert(SymbolID(rawValue: Int32(bitPattern: symbol)))
            })
        }
        return status == 1 ? query.required : nil
    }
}

package func collectInlineMetadataDependenciesWithLean(
    roots: [SymbolID],
    dependencies: @escaping (InlineMetadataDependencyNode) -> [InlineMetadataDependencyNode]
) -> Set<SymbolID> {
    requireLeanResult(LeanParser.inlineMetadataDependencies(roots: roots, dependencies: dependencies))
}

extension LeanParser {
    private enum RebindingEvent: UInt64 {
        case label = 0
        case copy = 1
        case symbolRef = 2
        case write = 3
    }

    private static let inlineParameterRebindingEntry = featureSymbol(
        "kswiftk_lean_batch_inline_parameter_rebinding", as: LeanBatchCall.EntryPoint.self
    )

    static func inlineReboundSymbols(in body: [KIRInstruction]) -> Set<SymbolID>? {
        var words: [UInt64] = []
        var symbolRefCount = 0

        func append(_ event: RebindingEvent, _ expr: UInt64 = 0, _ operand: UInt64 = 0) {
            words.append(event.rawValue)
            words.append(expr)
            words.append(operand)
        }

        for instruction in body {
            switch instruction {
            case .label:
                append(.label)
            case let .copy(from, to):
                append(.copy, UInt64(UInt32(bitPattern: to.rawValue)), UInt64(UInt32(bitPattern: from.rawValue)))
            case let .constValue(result, .symbolRef(symbol)):
                append(.symbolRef, UInt64(UInt32(bitPattern: result.rawValue)), UInt64(UInt32(bitPattern: symbol.rawValue)))
                symbolRefCount += 1
            default:
                InlineDefinedExprIndex.forEachDefinedExpr(of: instruction) { expr in
                    append(.write, UInt64(UInt32(bitPattern: expr.rawValue)))
                }
            }
        }

        guard symbolRefCount > 0 else { return [] }
        guard case let .success(result) = LeanBatchCall.invoke(
            inlineParameterRebindingEntry, input: words, outputCapacity: symbolRefCount
        ) else { return nil }

        var rebound: Set<SymbolID> = []
        for word in result {
            guard let rawValue = UInt32(exactly: word) else { return nil }
            rebound.insert(SymbolID(rawValue: Int32(bitPattern: rawValue)))
        }
        return rebound
    }
}

extension LeanParser {
    private enum InlineInvokeOperation: UInt64 {
        case constant, copy, redefine, call, virtualCall
    }

    private static let callbackInvokeNames: Set<String> = Set([
        "kk_function_invoke",
        "kk_function_invoke_0",
        "kk_function_invoke_2",
        "kk_function_invoke_3",
        "kk_function_invoke_4",
        "kk_function_invoke_5",
        "kk_function_invoke_6",
        "kk_suspend_function_invoke",
        "kk_suspend_function_invoke_0",
        "kk_suspend_function_invoke_2",
        "kk_suspend_function_invoke_3",
        "kk_suspend_function_invoke_4",
        "kk_suspend_function_invoke_5",
        "kk_suspend_function_invoke_6",
    ] + (7...22).map { "kk_function_invoke_\($0)" })

    static func inferConcretePrimitiveInvokeResultTypes(
        in function: KIRFunction,
        types: TypeSystem,
        interner: StringInterner
    ) -> [KIRExprID: TypeID] {
        let parameterReturns = Dictionary(uniqueKeysWithValues: function.params.compactMap { parameter -> (SymbolID, TypeID)? in
            guard case let .functionType(callbackType) = types.kind(of: parameter.type),
                  case .primitive(_, .nonNull) = types.kind(of: callbackType.returnType)
            else { return nil }
            return (parameter.symbol, callbackType.returnType)
        })
        guard !parameterReturns.isEmpty else { return [:] }

        func word(_ rawValue: Int32?) -> UInt64 {
            rawValue.map { UInt64(UInt32(bitPattern: $0)) } ?? UInt64.max
        }

        var input: [UInt64] = []
        var callCount = 0

        func append(
            _ operation: InlineInvokeOperation,
            _ result: KIRExprID?,
            _ operand: KIRExprID? = nil,
            _ thrown: KIRExprID? = nil,
            parameterReturn: TypeID? = nil
        ) {
            input.append(operation.rawValue)
            input.append(word(result?.rawValue))
            input.append(word(operand?.rawValue))
            input.append(word(thrown?.rawValue))
            input.append(word(parameterReturn?.rawValue))
        }

        for instruction in function.body {
            switch instruction {
            case let .constValue(result, .symbolRef(symbol)):
                append(.constant, result, parameterReturn: parameterReturns[symbol])
            case let .constValue(result, _), let .binary(_, _, _, result), let .unary(_, _, result),
                 let .nullAssert(_, result), let .loadGlobal(result, _):
                append(.redefine, result)
            case let .copy(from, to):
                append(.copy, to, from)
            case let .call(symbol, callee, arguments, result, _, thrown, _, _):
                let callback = callbackInvokeNames.contains(interner.resolve(callee)) ? arguments.first : nil
                append(.call, result, callback, thrown, parameterReturn: symbol.flatMap { parameterReturns[$0] })
                if result != nil { callCount += 1 }
            case let .virtualCall(_, _, _, _, result, _, thrown, _):
                append(.virtualCall, result, nil, thrown)
            default:
                break
            }
        }

        guard callCount > 0 else { return [:] }
        let output = inlinePrimitiveInvokeResultWords(input, callCount: callCount)
        var result: [KIRExprID: TypeID] = [:]
        for index in stride(from: 0, to: output.count, by: 2) {
            let expression = KIRExprID(rawValue: Int32(bitPattern: UInt32(output[index])))
            let type = TypeID(rawValue: Int32(bitPattern: UInt32(output[index + 1])))
            result[expression] = type
        }
        return result
    }

    private static func inlinePrimitiveInvokeResultWords(_ words: [UInt64], callCount: Int) -> [UInt64] {
        guard let invoke = wordTransport?.invoke else {
            preconditionFailure("Lean imported inline invoke result inference is unavailable")
        }

        // Use the generated framing, but keep the output buffer bounded by
        // the number of calls, rather than by the size of the instruction stream.
        typealias Request = InlinePrimitiveInvokeResultsFFIInput
        let input = Request(words: words).encodeInvocationWords()
        let (pairWords, pairOverflow) = callCount.multipliedReportingOverflow(by: 2)
        let (capacity, capacityOverflow) = pairWords.addingReportingOverflow(Request.fixedOutputWidth)
        guard !pairOverflow, !capacityOverflow, capacity <= Int.max / MemoryLayout<UInt64>.stride else {
            preconditionFailure("Lean imported inline invoke result inference returned an invalid plan")
        }
        return withUnsafeTemporaryAllocation(of: UInt64.self, capacity: capacity) { output in
            output.initialize(repeating: 0)
            let written = input.withUnsafeBufferPointer { invoke($0.baseAddress, $0.count, output.baseAddress, capacity) }
            guard written >= UInt64(Request.fixedOutputWidth), written <= UInt64(capacity),
                  let result = Request.decode(UnsafeBufferPointer(output), at: 0, written: Int(written)),
                  result.valid == 1, result.words.count.isMultiple(of: 2) else {
                preconditionFailure("Lean imported inline invoke result inference returned an invalid plan")
            }
            return result.words
        }
    }

}

extension LeanParser {
    static func inlineRecursiveCallees(in graph: [[Int]]) -> [Int]? {
        guard !graph.isEmpty else { return [] }
        guard graph.count <= Int32.max else { return nil }
        var input: [UInt64] = [UInt64(graph.count)]
        input.reserveCapacity(graph.reduce(1) { $0 + $1.count + 1 })
        for targets in graph {
            input.append(UInt64(targets.count))
            for target in targets {
                guard target >= 0, target < graph.count else { return nil }
                input.append(UInt64(target))
            }
        }
        guard let result = runScan(
            InlineRecursiveCalleesInput(words: input),
            capacityBoost: graph.count + 4
        ), result.valid != 0, result.positions.count <= graph.count else { return nil }
        var positions: [Int] = []
        positions.reserveCapacity(result.positions.count)
        for word in result.positions {
            guard let position = Int(exactly: word), position >= 0, position < graph.count else { return nil }
            positions.append(position)
        }
        return positions
    }
}

extension LeanParser {
    typealias InlineSnapshotDependency = (symbol: SymbolID, isBodylessCall: Bool)

    private typealias AppendSnapshotDependency = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt8) -> Void
    private typealias ScanSnapshotDependencies = @convention(c) (
        UnsafeMutableRawPointer, UInt32, UnsafeMutableRawPointer, AppendSnapshotDependency
    ) -> Void
    private typealias EmitInlineSnapshot = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void
    private typealias ScheduleInlineSnapshots = @convention(c) (
        UnsafePointer<UInt32>?, Int, UnsafeMutableRawPointer, ScanSnapshotDependencies, EmitInlineSnapshot
    ) -> UInt8

    private static let inlineSnapshotScheduleEntry = featureSymbol(
        "kswiftk_lean_parser_inline_snapshot_schedule", as: ScheduleInlineSnapshots.self
    )

    private final class InlineSnapshotScheduleState {
        let dependencies: (SymbolID) -> [InlineSnapshotDependency]
        var order: [SymbolID] = []

        init(dependencies: @escaping (SymbolID) -> [InlineSnapshotDependency]) {
            self.dependencies = dependencies
        }
    }

    static func inlineSnapshotSchedule(
        roots: [SymbolID],
        dependencies: @escaping (SymbolID) -> [InlineSnapshotDependency]
    ) -> [SymbolID]? {
        guard let schedule = inlineSnapshotScheduleEntry else { return nil }
        let state = InlineSnapshotScheduleState(dependencies: dependencies)
        let status = roots.map { UInt32(bitPattern: $0.rawValue) }.withUnsafeBufferPointer { input in
            schedule(
                input.baseAddress, input.count, Unmanaged.passUnretained(state).toOpaque(),
                { opaque, symbol, output, append in
                    let state = Unmanaged<InlineSnapshotScheduleState>.fromOpaque(opaque).takeUnretainedValue()
                    for dependency in state.dependencies(SymbolID(rawValue: Int32(bitPattern: symbol))) {
                        append(output, UInt32(bitPattern: dependency.symbol.rawValue), dependency.isBodylessCall ? 1 : 0)
                    }
                },
                { opaque, symbol in
                    let state = Unmanaged<InlineSnapshotScheduleState>.fromOpaque(opaque).takeUnretainedValue()
                    state.order.append(SymbolID(rawValue: Int32(bitPattern: symbol)))
                }
            )
        }
        return status == 1 ? state.order : nil
    }
}

extension LeanParser {
    private typealias ReadInlineArgumentDefinition =
        @convention(c) (UnsafeRawPointer, Int, UInt32) -> UInt64

    private typealias InlineArgumentAlreadyUnboxed = @convention(c) (
        UnsafeRawPointer?, Int, UInt32, ReadInlineArgumentDefinition, UnsafePointer<UInt32>?, Int
    ) -> UInt64

    private static let inlineArgumentAlreadyUnboxedEntry = featureSymbol(
        "kswiftk_lean_parser_inline_argument_already_unboxed", as: InlineArgumentAlreadyUnboxed.self
    )

    private static let readInlineArgumentDefinition: ReadInlineArgumentDefinition = { context, index, value in
        let instruction = context.assumingMemoryBound(to: KIRInstruction.self)[index]
        switch instruction {
        case let .copy(from, to) where to.rawValue == Int32(bitPattern: value):
            return (1 << 32) | UInt64(UInt32(bitPattern: from.rawValue))
        case let .call(_, callee, _, result?, _, _, _, _) where result.rawValue == Int32(bitPattern: value):
            return (2 << 32) | UInt64(UInt32(bitPattern: callee.rawValue))
        default:
            return 0
        }
    }

    static func inlineArgumentAlreadyUnboxed(
        _ argument: KIRExprID,
        in instructions: [KIRInstruction],
        unboxCallees: Set<InternedString>
    ) -> Bool? {
        guard let entry = inlineArgumentAlreadyUnboxedEntry else { return nil }
        let calleeIDs = unboxCallees.map { UInt32(bitPattern: $0.rawValue) }
        let result = instructions.withUnsafeBufferPointer { body in
            calleeIDs.withUnsafeBufferPointer { callees in
                entry(
                    body.baseAddress.map(UnsafeRawPointer.init), body.count, UInt32(bitPattern: argument.rawValue),
                    readInlineArgumentDefinition, callees.baseAddress, callees.count
                )
            }
        }
        return switch result {
        case 0: false
        case 1: true
        default: nil
        }
    }
}

// MARK: - InlineExpansionTarget

extension LeanParser {
    enum InlineExpansionTarget: UInt8 {
        case missing = 0
        case explicitBody = 1
        case explicitDescriptor = 2
        case namedBody = 3
        case namedDescriptor = 4
    }

    static func inlineExpansionTarget(_ input: InlineExpansionTargetInput) -> InlineExpansionTarget {
        let result = requireLeanResult(bindings?.scalars.inlineExpansionTarget.call(input))
        return requireLeanResult(InlineExpansionTarget(rawValue: result.decision))
    }
}

// MARK: - InlineTypeSubstitution

extension LeanParser {
    private static let inlineTypeSubstitutionEntry = featureSymbol(
        "kswiftk_lean_batch_inline_type_substitution", as: LeanBatchCall.EntryPoint.self
    )

    static func inlineTypeSubstitutions(
        _ pairs: [(TypeID, TypeID)],
        types: TypeSystem,
        typeVarBySymbol: [SymbolID: TypeVarID],
        variableCount: Int
    ) -> [TypeVarID: TypeID]? {
        var nodes: [TypeID] = []
        var nodeIndices: [TypeID: UInt64] = [:]
        func index(of type: TypeID) -> UInt64 {
            if let existing = nodeIndices[type] { return existing }
            let index = UInt64(nodes.count)
            nodeIndices[type] = index
            nodes.append(type)
            return index
        }

        var input: [UInt64] = [0, UInt64(variableCount), UInt64(pairs.count)]
        for (expected, actual) in pairs {
            input.append(index(of: expected))
            input.append(index(of: actual))
        }

        var nextNode = 0
        while nextNode < nodes.count {
            let type = nodes[nextNode]
            nextNode += 1
            switch types.kind(of: type) {
            case let .typeParam(parameter):
                if let variable = typeVarBySymbol[parameter.symbol] {
                    input.append(contentsOf: [1, UInt64(variable.rawValue)])
                } else {
                    input.append(0)
                }
            case let .classType(nominal):
                input.append(contentsOf: [2, UInt64(UInt32(bitPattern: nominal.classSymbol.rawValue)), UInt64(nominal.args.count)])
                for argument in nominal.args {
                    switch argument {
                    case let .invariant(payload), let .in(payload), let .out(payload):
                        input.append(index(of: payload))
                    case .star:
                        input.append(.max)
                    }
                }
            case let .functionType(function):
                input.append(contentsOf: [3, function.receiver.map { index(of: $0) } ?? .max, UInt64(function.params.count)])
                for parameter in function.params {
                    input.append(index(of: parameter))
                }
                input.append(index(of: function.returnType))
            case let .kClassType(kClass):
                input.append(contentsOf: [4, index(of: kClass.argument)])
            case .intersection:
                let nonNullable = types.makeNonNullable(type)
                switch types.kind(of: nonNullable) {
                case .classType, .functionType, .kClassType:
                    input.append(contentsOf: [5, index(of: nonNullable)])
                default:
                    input.append(0)
                }
            default:
                input.append(0)
            }
        }
        input[0] = UInt64(nodes.count)

        guard case let .success(output) = LeanBatchCall.invoke(
            inlineTypeSubstitutionEntry, input: input, outputCapacity: variableCount
        ), output.count == variableCount else { return nil }

        var substitution: [TypeVarID: TypeID] = [:]
        for (variable, node) in output.enumerated() where node != .max {
            guard node < UInt64(nodes.count) else { return nil }
            substitution[TypeVarID(rawValue: Int32(variable))] = nodes[Int(node)]
        }
        return substitution
    }
}

// MARK: - ReifiedTypeTokenCapture

extension LeanParser {
    private static let reifiedTypeTokenCaptureEntry = featureSymbol(
        "kswiftk_lean_parser_reified_type_token_capture", as: WordPlan.self
    )

    static func reifiedTypeTokenCapture(_ input: [UInt64], outputCapacity: Int) -> [SymbolID]? {
        guard let entry = reifiedTypeTokenCaptureEntry, input.count >= 2, outputCapacity >= 0 else { return nil }
        var output = Array(repeating: UInt64.max, count: max(1, outputCapacity))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count != UInt64.max, count <= UInt64(outputCapacity) else { return nil }
        return output[0..<Int(count)].map {
            SymbolID(rawValue: Int32(bitPattern: UInt32(truncatingIfNeeded: $0)))
        }
    }
}

// MARK: - IntroducedAtWrapper

extension LeanParser {
    struct IntroducedAtWrapperLayout {
        let prefixEnd: Int
        let valueEnd: Int
        let defaults: [Bool]
        let varargs: [Bool]
        let nonLocalReturns: [Bool]
        let unsafeVarianceIndices: [Int]
    }

    static func introducedAtWrapperLayout(
        parameterCount: Int,
        isInline: Bool,
        signature: FunctionSignature,
        retainedIndices: [Int],
        preservesDefaults: Bool
    ) throws -> IntroducedAtWrapperLayout? {
        guard retainedIndices.allSatisfy({ $0 >= 0 }) else { return nil }
        let defaults = signature.valueParameterHasDefaultValues
        let varargs = signature.valueParameterIsVararg
        let nonLocalReturns = signature.valueParameterAllowsNonLocalReturn
        let unsafeVarianceCount = signature.valueParameterUnsafeVarianceTypeParameterSymbols.count

        var words = defaults.map { $0 ? UInt64(1) : 0 }
        words.append(contentsOf: varargs.map { $0 ? 1 : 0 })
        words.append(contentsOf: nonLocalReturns.map { $0 ? 1 : 0 })
        words.append(contentsOf: retainedIndices.map(UInt64.init))
        guard let result = runScan(IntroducedAtWrapperInput(
            words: words,
            parameterCount: UInt64(parameterCount),
            valueCount: UInt64(signature.parameterTypes.count),
            reifiedCount: UInt64(signature.reifiedTypeParameterIndices.count),
            isInline: isInline,
            preservesDefaults: preservesDefaults,
            defaultCount: UInt64(defaults.count),
            varargCount: UInt64(varargs.count),
            nonLocalReturnCount: UInt64(nonLocalReturns.count),
            unsafeVarianceCount: UInt64(unsafeVarianceCount)
        )) else {
            throw CompilerPipelineError.invalidInput("Lean @IntroducedAt wrapper layout is unavailable.")
        }
        guard result.valid else { return nil }
        let unsafeVarianceIndices = zip(retainedIndices, result.metadata).compactMap { index, flags in
            (flags & 8) != 0 ? index : nil
        }
        guard result.prefixCount <= result.valueEnd,
              result.valueEnd <= UInt64(parameterCount),
              result.valueEnd - result.prefixCount == UInt64(signature.parameterTypes.count),
              result.metadata.count == retainedIndices.count,
              result.metadata.allSatisfy({ $0 < 16 }),
              retainedIndices.allSatisfy({ $0 < signature.parameterTypes.count }),
              unsafeVarianceIndices.allSatisfy({ $0 < unsafeVarianceCount })
        else {
            throw CompilerPipelineError.invalidInput("Lean @IntroducedAt wrapper layout is malformed.")
        }
        return IntroducedAtWrapperLayout(
            prefixEnd: Int(result.prefixCount),
            valueEnd: Int(result.valueEnd),
            defaults: result.metadata.map { ($0 & 1) != 0 },
            varargs: result.metadata.map { ($0 & 2) != 0 },
            nonLocalReturns: result.metadata.map { ($0 & 4) != 0 },
            unsafeVarianceIndices: unsafeVarianceIndices
        )
    }
}
