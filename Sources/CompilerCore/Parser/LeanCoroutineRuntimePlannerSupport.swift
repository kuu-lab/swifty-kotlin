import Foundation

public enum LeanCoroutineLivenessPlanner {
    public static func solve(
        successors: [[Int]],
        uses: [[Int]],
        defs: [[Int]],
        variableCount: Int
    ) -> (liveIn: [[Int]], liveOut: [[Int]])? {
        guard variableCount >= 0,
              successors.allSatisfy({ $0.allSatisfy { $0 >= 0 } }),
              uses.allSatisfy({ $0.allSatisfy { $0 >= 0 } }),
              defs.allSatisfy({ $0.allSatisfy { $0 >= 0 } })
        else { return nil }
        guard let result = LeanParser.computeCoroutineLiveness(
            successors: successors.map { $0.map(UInt.init) },
            uses: uses.map { $0.map(UInt.init) },
            defs: defs.map { $0.map(UInt.init) },
            variableCount: variableCount
        ) else { return nil }
        return (
            liveIn: result.liveIn.map { $0.compactMap(Int.init) },
            liveOut: result.liveOut.map { $0.compactMap(Int.init) }
        )
    }
}

public enum LeanCoroutineResumePlanner {
    public struct Input: Equatable, Sendable {
        public var isFirstBlock: Bool
        public var hasTransition: Bool
        public var hasThrownResultSlot: Bool
        public var isMutexAcquisition: Bool
        public var hasOverrideSlot: Bool
        public var hasPlanSlot: Bool

        public init(
            isFirstBlock: Bool,
            hasTransition: Bool,
            hasThrownResultSlot: Bool,
            isMutexAcquisition: Bool,
            hasOverrideSlot: Bool,
            hasPlanSlot: Bool
        ) {
            self.isFirstBlock = isFirstBlock
            self.hasTransition = hasTransition
            self.hasThrownResultSlot = hasThrownResultSlot
            self.isMutexAcquisition = isMutexAcquisition
            self.hasOverrideSlot = hasOverrideSlot
            self.hasPlanSlot = hasPlanSlot
        }

    }

    public enum ExceptionRoute: UInt64, Equatable, Sendable {
        case copyIntoThrownSlot = 0
        case exitContinuationAndRethrow = 1
    }

    public enum SlotSource: UInt64, Equatable, Sendable {
        case none = 0
        case plan = 1
        case override = 2
    }

    public struct Decision: Equatable, Sendable {
        public let needsDispatcherEntry: Bool
        public let exceptionRoute: ExceptionRoute
        public let skipCancellationCheck: Bool
        public let slotSource: SlotSource
    }

    public static func decision(_ input: Input) -> Decision? {
        guard let encoded = LeanParser.coroutineResumeDecision(
            isFirstBlock: input.isFirstBlock, hasTransition: input.hasTransition,
            hasThrownResultSlot: input.hasThrownResultSlot, isMutexAcquisition: input.isMutexAcquisition,
            hasOverrideSlot: input.hasOverrideSlot, hasPlanSlot: input.hasPlanSlot
        ) else { return nil }
        let route: ExceptionRoute = switch encoded.exceptionRoute {
        case .copyIntoThrownSlot: .copyIntoThrownSlot
        case .exitContinuationAndRethrow: .exitContinuationAndRethrow
        }
        let source: SlotSource = switch encoded.slotSource {
        case .none: .none
        case .plan: .plan
        case .override: .override
        }
        return Decision(
            needsDispatcherEntry: encoded.needsDispatcherEntry,
            exceptionRoute: route,
            skipCancellationCheck: encoded.skipCancellationCheck,
            slotSource: source
        )
    }


    public static func authoritativeDecision(_ input: Input) -> Decision {
        requireLeanResult(decision(input))
    }
}

public enum LeanGCFrameExitPlanner {
    public enum Event: Int {
        case frameLeave = 0
        case shadowPop = 1
        case stackTraceExit = 2
        case returnValue = 3
    }

    public struct Plan {
        public let rootFrameExitCount: Int
        public let handoffPendingRoot: Bool
        public let events: [Event]
    }

    public static func plan(rootFrameInstalled: Bool, handoffReturn: Bool, exceptional: Bool) -> Plan? {
        let input: [UInt64] = [
            rootFrameInstalled ? 1 : 0,
            handoffReturn ? 1 : 0,
            exceptional ? 1 : 0,
        ]
        guard let output = LeanParser.gcFrameExitPlan(input),
              output.count >= 3,
              let eventCount = Int(exactly: output[2]),
              output.count == 3 + eventCount
        else { return nil }
        guard let rootFrameExitCount = Int(exactly: output[0]) else { return nil }
        var events: [Event] = []
        events.reserveCapacity(eventCount)
        for word in output.dropFirst(3) {
            guard let raw = Int(exactly: word), let event = Event(rawValue: raw) else { return nil }
            events.append(event)
        }
        return Plan(
            rootFrameExitCount: rootFrameExitCount,
            handoffPendingRoot: output[1] != 0,
            events: events
        )
    }
}

public enum LeanGCRootClearancePlanner {
    // Plans clearance for zero-based expression bit indices. Slot ordinals must
    // be unique: a shared slot cannot prove which expression keeps it live, so
    // the conservative result for that malformed allocation is an empty plan.
    public static func plan(
        candidates: [Int32],
        live: [Int32],
        slots: [Int32: Int],
        rootCount: Int
    ) -> [Int32]? {
        guard rootCount >= 0,
              candidates.allSatisfy({ $0 >= 0 }),
              live.allSatisfy({ $0 >= 0 }),
              slots.allSatisfy({ $0.key >= 0 && $0.value >= 0 })
        else { return nil }

        let ordinals = slots.values.sorted()
        if Set(ordinals).count != ordinals.count {
            return []
        }
        let maxIndex = ([-1] + candidates.map(Int.init) + live.map(Int.init) + slots.keys.map(Int.init)).max() ?? -1
        let valueCount = maxIndex + 1
        var liveWords = Array(repeating: UInt64(0), count: valueCount)
        for expression in live {
            liveWords[Int(expression)] = 1
        }
        var slotWords = Array(repeating: UInt64(rootCount), count: valueCount)
        for (expression, slot) in slots {
            slotWords[Int(expression)] = UInt64(slot)
        }

        var input: [UInt64] = [
            UInt64(rootCount),
            UInt64(candidates.count),
            UInt64(valueCount),
        ]
        input.reserveCapacity(3 + candidates.count + valueCount * 2)
        input.append(contentsOf: candidates.map { UInt64(bitPattern: Int64($0)) })
        input.append(contentsOf: liveWords)
        input.append(contentsOf: slotWords)
        guard let output = LeanParser.gcRootClearancePlan(input, candidateCount: candidates.count),
              let count = Int(exactly: output.first ?? UInt64.max),
              output.count == count + 1
        else { return nil }
        let allowed = Set(candidates)
        var plan: [Int32] = []
        plan.reserveCapacity(count)
        for word in output.dropFirst() {
            guard word <= UInt64(Int32.max), let expression = Int32(exactly: word), allowed.contains(expression) else { return nil }
            plan.append(expression)
        }
        return plan
    }
}

public enum LeanGCRootFramePlanner {
    package enum InstructionKind: UInt32, Sendable {
        case nop = 0
        case beginBlock = 1
        case endBlock = 2
        case label = 3
        case jump = 4
        case jumpIfEqual = 5
        case constValue = 6
        case binary = 7
        case unary = 8
        case nullAssert = 9
        case call = 10
        case virtualCall = 11
        case jumpIfNotNull = 12
        case copy = 13
        case storeGlobal = 14
        case loadGlobal = 15
        case rethrow = 16
        case returnIfEqual = 17
        case returnUnit = 18
        case returnValue = 19
        case nonLocalReturn = 20
        case beginNonLocalReturnScope = 21
        case endNonLocalReturnScope = 22
        case resumeNonLocalReturn = 23
        case beginFinallyCleanup = 24
        case endFinallyCleanup = 25
        case beginFinallyGuard = 26
        case endFinallyGuard = 27
    }

    public struct Plan: Equatable, Sendable {
        public let expressionIDs: [Int32]
        public let parameterSlots: [Int]
        public let expressionSlots: [Int]
    }

    package static func appendInstruction(
        _ kind: InstructionKind,
        expressionIDs: [Int32],
        rootEligible: [Bool],
        to words: inout [UInt64]
    ) -> Bool {
        guard expressionIDs.count == rootEligible.count,
              !expressionIDs.isEmpty,
              expressionIDs.count <= Int(UInt32.max)
        else { return false }
        if words.isEmpty { words.append(0) }
        guard words[0] < UInt64.max else { return false }
        words[0] += 1
        words.append((UInt64(kind.rawValue) << 32) | UInt64(expressionIDs.count))
        for (expressionID, isRootEligible) in zip(expressionIDs, rootEligible) {
            var field = UInt64(UInt32(bitPattern: expressionID))
            if isRootEligible { field |= 0x8000000000000000 }
            words.append(field)
        }
        return true
    }

    public static func plan(
        parameterIndices: [Int],
        instructionWords: [UInt64]
    ) -> Plan? {
        guard parameterIndices.allSatisfy({ $0 >= 0 && UInt64($0) <= UInt64(UInt32.max) }),
              parameterIndices.count <= Int.max - instructionWords.count - 2
        else { return nil }
        var input: [UInt64] = [UInt64(parameterIndices.count)]
        input.append(contentsOf: parameterIndices.map(UInt64.init))
        input.append(instructionWords.first ?? 0)
        input.append(contentsOf: instructionWords.dropFirst())
        guard let result = LeanParser.runScan(
            GCRootFramePlanScanInput(values: input),
            capacityBoost: instructionWords.count
        ), result.valid != 0, !result.output.isEmpty,
              let expressionCount = Int(exactly: result.output[0]),
              expressionCount <= Int.max - parameterIndices.count - 1
        else { return nil }

        let slotsOffset = 1 + expressionCount
        let (expectedCount, overflow) = slotsOffset.addingReportingOverflow(parameterIndices.count + expressionCount)
        guard !overflow, result.output.count == expectedCount else { return nil }
        let expressionIDs = result.output[1 ..< slotsOffset].map { Int32(bitPattern: UInt32(truncatingIfNeeded: $0)) }
        guard zip(expressionIDs, expressionIDs.dropFirst()).allSatisfy({ pair in pair.0 < pair.1 }) else { return nil }
        let parameterSlots = result.output[slotsOffset ..< slotsOffset + parameterIndices.count]
            .compactMap { Int(exactly: $0) }
        let expressionSlots = result.output[slotsOffset + parameterIndices.count ..< expectedCount]
            .compactMap { Int(exactly: $0) }
        guard parameterSlots.count == parameterIndices.count,
              expressionSlots.count == expressionCount,
              parameterSlots.enumerated().allSatisfy({ $0.element == $0.offset }),
              expressionSlots.enumerated().allSatisfy({ $0.element == parameterIndices.count + $0.offset })
        else { return nil }
        return Plan(expressionIDs: expressionIDs, parameterSlots: parameterSlots, expressionSlots: expressionSlots)
    }

    private enum Source: UInt8 {
        case type
        case declaredGlobal
        case undeclaredGlobal
    }

    public static func isReferenceType(_ type: TypeKind?) -> Bool {
        classify(typeInput(type, source: .type, isThreadLocal: false))
    }

    public static func isGlobalRoot(
        declaredGlobal: KIRGlobal?,
        typeSystem: TypeSystem?,
        importedThreadLocal: () -> Bool,
        importedKind: () -> SymbolKind?
    ) -> Bool {
        if let declaredGlobal {
            let type = declaredGlobal.isThreadLocal ? nil : typeSystem?.kind(of: declaredGlobal.type)
            return classify(typeInput(type, source: .declaredGlobal, isThreadLocal: declaredGlobal.isThreadLocal))
        }
        let isThreadLocal = importedThreadLocal()
        let kind: UInt8 = switch isThreadLocal ? nil : importedKind() {
        case nil: 0
        case .object: 1
        case .property: 2
        case .field: 3
        case .backingField: 4
        case .package, .class, .interface, .enumClass, .annotationClass, .typeAlias, .function,
             .constructor, .typeParameter, .valueParameter, .local, .label: 5
        }
        return classify(GCRootClassificationInput(
            source: Source.undeclaredGlobal.rawValue, kind: kind, nullability: 0, isThreadLocal: isThreadLocal ? 1 : 0
        ))
    }

    private static func classify(_ input: GCRootClassificationInput) -> Bool {
        requireLeanResult(LeanParser.classifyGCRoot(input))
    }

    private static func typeInput(_ type: TypeKind?, source: Source, isThreadLocal: Bool) -> GCRootClassificationInput {
        let (kind, nullability): (UInt8, UInt8) = switch type {
        case nil: (0, 0)
        case .error: (1, 0)
        case .unit: (2, 0)
        case .nullableUnit: (3, 0)
        case .platformUnit: (4, 0)
        case .nothing: (5, 0)
        case .any: (6, 0)
        case .stringStruct: (7, 0)
        case .primitive(_, .nonNull): (8, 0)
        case .primitive(_, .nullable): (8, 1)
        case .primitive(_, .platformType): (8, 2)
        case .classType: (9, 0)
        case .typeParam: (10, 0)
        case .functionType: (11, 0)
        case .intersection: (12, 0)
        case .kClassType: (13, 0)
        }
        return GCRootClassificationInput(
            source: source.rawValue, kind: kind, nullability: nullability, isThreadLocal: isThreadLocal ? 1 : 0
        )
    }

    public static func slots(
        parameterIndices: [Int],
        expressionIDs: [Int32]
    ) -> (parameterSlots: [Int], expressionSlots: [Int])? {
        LeanParser.gcRootFrameSlots(parameterIndices: parameterIndices, expressionIDs: expressionIDs)
    }
}

public enum LeanStackMapFramePlanner {
    public static func frames(_ pcs: [UInt64]) -> [(pc: Int, delta: Int)]? {
        LeanParser.stackMapFrames(Array(Set(pcs)))
    }
}

enum LeanSuspendArgumentReshapePlanner {
    static func reshape(argCount: Int, masks: Int) -> [Int]? {
        LeanParser.suspendArgumentReshape(argCount: argCount, masks: masks)
    }

    static func authoritativeReshape(argCount: Int, masks: Int) -> [Int] {
        requireLeanResult(reshape(argCount: argCount, masks: masks))
    }
}

public enum LeanSuspendConversionPlanner {
    public enum SourceKind: UInt64 {
        case functionType = 0
        case classDirectFunction = 1
        case classInheritedOnly = 2
        case classNoFunction = 3
        case other = 4
    }

    public enum Decision: UInt64 {
        case reject = 0
        case useDirect = 1
        case useInherited = 2
    }

    public static func decide(
        targetIsSuspendFunction: Bool,
        sourceKind: SourceKind,
        sourceIsSuspend: Bool,
        sourceNonNull: Bool
    ) -> Decision {
        guard let decision = LeanParser.suspendConversionDecision(
            targetIsSuspendFunction: targetIsSuspendFunction,
            kind: UInt8(sourceKind.rawValue), isSuspend: sourceIsSuspend, nonNull: sourceNonNull
        ) else {
            preconditionFailure("LeanSuspendConversionPlanner did not return a valid result")
        }
        return switch decision {
        case .reject: .reject
        case .useDirect: .useDirect
        case .useInherited: .useInherited
        }
    }
}

public enum LeanTailResultConversionPlanner {
    public enum CallRoute: UInt8, Equatable {
        case reject = 0
        case suspendedToken = 1
        case forwardDerivedResult = 2
    }

    public static func leanRoute(
        forCalleeName name: String,
        isVirtual: Bool,
        hasSymbol: Bool,
        isSuspendCall: Bool,
        hasDerivedArgument: Bool,
        hasResult: Bool
    ) -> CallRoute? {
        guard let route = LeanParser.tailResultConversionRoute(
            bytes: [UInt8](name.utf8),
            isVirtual: isVirtual,
            hasSymbol: hasSymbol,
            isSuspendCall: isSuspendCall,
            hasDerivedArgument: hasDerivedArgument,
            hasResult: hasResult
        ) else { return nil }
        return CallRoute(rawValue: route)
    }

    public static func fallbackRoute(
        forCalleeName name: String,
        isVirtual: Bool,
        hasSymbol: Bool,
        isSuspendCall: Bool,
        hasDerivedArgument: Bool,
        hasResult: Bool
    ) -> CallRoute {
        guard !isVirtual, !hasSymbol, !isSuspendCall else { return .reject }
        if name == "kk_coroutine_suspended" { return .suspendedToken }
        let isConversion = name.hasPrefix("kk_op_cast")
            || name.hasPrefix("kk_unbox")
            || name.hasPrefix("kk_box")
            || name.hasPrefix("kk_int_narrow")
            || name.hasPrefix("kk_long_narrow")
        return isConversion && hasDerivedArgument && hasResult ? .forwardDerivedResult : .reject
    }

    public static func routeWithFallback(
        forCalleeName name: String,
        isVirtual: Bool,
        hasSymbol: Bool,
        isSuspendCall: Bool,
        hasDerivedArgument: Bool,
        hasResult: Bool
    ) -> CallRoute {
        leanRoute(
            forCalleeName: name,
            isVirtual: isVirtual,
            hasSymbol: hasSymbol,
            isSuspendCall: isSuspendCall,
            hasDerivedArgument: hasDerivedArgument,
            hasResult: hasResult
        ) ?? fallbackRoute(
            forCalleeName: name,
            isVirtual: isVirtual,
            hasSymbol: hasSymbol,
            isSuspendCall: isSuspendCall,
            hasDerivedArgument: hasDerivedArgument,
            hasResult: hasResult
        )
    }
}

public enum LeanThrownChannelPlanner {
    public enum Plan: UInt8 {
        case storeResult = 1
        case storeCopyTarget = 2
        case branchOnNonzero = 3
    }

    public static func plan(hasSlot: Bool, hasResult: Bool, hasCopyTarget: Bool) -> Plan? {
        guard let plan = LeanParser.thrownSlotPlan(
            hasSlot: hasSlot,
            hasResult: hasResult,
            hasCopyTarget: hasCopyTarget
        ) else {
            preconditionFailure("Lean throw channel planner is unavailable")
        }
        return switch plan {
        case .missingSlot: nil
        case .storeResult: .storeResult
        case .storeCopyTarget: .storeCopyTarget
        case .branchOnNonzero: .branchOnNonzero
        }
    }
}

public enum LeanExceptionGuardPlanner {
    public struct Entry: Equatable {
        public let start: Int
        public let end: Int
        public let handler: Int
        public let sourceIndex: Int
    }

    public enum Plan {
        case entries([Entry])
        case unresolvable
    }

    public static func planTable(_ handlers: [(start: Int?, end: Int?, handler: Int?)]) -> Plan {
        guard let planned = authoritativePlan(handlers) else {
            preconditionFailure("LeanExceptionGuardPlanner did not return a valid result")
        }
        return planned
    }

    private static func authoritativePlan(_ handlers: [(start: Int?, end: Int?, handler: Int?)]) -> Plan? {
        var input: [UInt64] = [UInt64(handlers.count)]
        for (index, h) in handlers.enumerated() {
            input.append(h.start != nil ? 1 : 0)
            input.append(UInt64(h.start ?? 0))
            input.append(h.end != nil ? 1 : 0)
            input.append(UInt64(h.end ?? 0))
            input.append(h.handler != nil ? 1 : 0)
            input.append(UInt64(h.handler ?? 0))
            input.append(UInt64(index))
        }
        guard let scanResult = LeanParser.runScan(ExceptionGuardInput(words: input)),
              scanResult.valid != 0, !scanResult.output.isEmpty else { return nil }
        let output = scanResult.output
        if output[0] == 1 { return .unresolvable }
        guard output[0] == 0, output.count >= 2 else { return nil }
        let count = Int(output[1])
        guard output.count == 2 + count * 4 else { return nil }
        var entries: [Entry] = []
        for i in 0 ..< count {
            let base = 2 + i * 4
            entries.append(Entry(start: Int(output[base]), end: Int(output[base + 1]), handler: Int(output[base + 2]), sourceIndex: Int(output[base + 3])))
        }
        return .entries(entries)
    }
}

public enum LeanFinallyCleanupPlanner {
    public static func cleanupIndices(scopeIsFunction: [Bool], destinationPosition: Int) -> [Int]? {
        var input: [UInt64] = [UInt64(scopeIsFunction.count), UInt64(destinationPosition)]
        for isFunction in scopeIsFunction {
            input.append(isFunction ? 1 : 0)
        }
        guard let output = LeanParser.finallyCleanupPlan(input) else { return nil }
        return output.map(Int.init)
    }

    public static func authoritativeCleanupIndices(scopeIsFunction: [Bool], destinationPosition: Int) -> [Int] {
        requireLeanResult(cleanupIndices(scopeIsFunction: scopeIsFunction, destinationPosition: destinationPosition))
    }
}
