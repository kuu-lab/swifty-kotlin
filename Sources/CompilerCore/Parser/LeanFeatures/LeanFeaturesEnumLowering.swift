import Foundation

// MARK: - EnumSupport

extension LeanParser {
    private static let enumEntriesRewriteBinding = EnumEntriesRewriteScalar(resolve: resolveFeatureSymbol)

    static func isEnumEntriesRewriteEligible(isProperty: Bool, hasEntriesName: Bool, isSynthetic: Bool) -> Bool {
        let input = EnumEntriesRewriteInput(
            isProperty: isProperty,
            hasEntriesName: hasEntriesName,
            isSynthetic: isSynthetic
        )
        return requireLeanResult(enumEntriesRewriteBinding?.call(input)).eligible
    }
}

extension LeanParser {
    private typealias EnumEntryConstructorInitializationPlan =
        @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let enumEntryConstructorInitializationEntry = featureSymbol(
        "kswiftk_lean_parser_enum_entry_initialization_plan",
        as: EnumEntryConstructorInitializationPlan.self
    )

    static func enumEntryConstructorDefaultEvaluationOrder(
        suppliedParameters: [Bool],
        isVararg: [Bool],
        hasDefault: [Bool]
    ) -> [Int]? {
        let parameterCount = suppliedParameters.count
        guard isVararg.count == parameterCount,
              hasDefault.count == parameterCount,
              parameterCount <= (Int.max - 1) / 3,
              let entry = enumEntryConstructorInitializationEntry
        else { return nil }

        var input = [UInt64(parameterCount)]
        input.reserveCapacity(1 + 3 * parameterCount)
        for index in 0 ..< parameterCount {
            input.append(suppliedParameters[index] ? 1 : 0)
            input.append(isVararg[index] ? 1 : 0)
            input.append(hasDefault[index] ? 1 : 0)
        }
        var output = Array(repeating: UInt64.max, count: parameterCount + 1)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written != UInt64.max,
              written >= 1,
              written <= UInt64(output.count)
        else { return nil }
        guard let count = Int(exactly: output[0]) else { return nil }
        guard count == Int(written) - 1 else { return nil }

        var evaluationOrder: [Int] = []
        evaluationOrder.reserveCapacity(count)
        var previousIndex = -1
        for word in output[1 ..< Int(written)] {
            guard let index = Int(exactly: word),
                  index > previousIndex,
                  index < parameterCount
            else { return nil }
            evaluationOrder.append(index)
            previousIndex = index
        }
        return evaluationOrder
    }
}

struct EnumHeaderScanOutcome {
    let bodyFound: Bool
    let index: Int
}

extension LeanParser {
    /// Runs the Lean enum header scan over encoded token words.
    static func enumHeaderScan(_ input: [UInt64]) -> EnumHeaderScanOutcome? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(EnumHeaderScanInput(words: Array(input.dropFirst()))) else { return nil }
        return EnumHeaderScanOutcome(bodyFound: result.bodyFound != 0, index: Int(result.index))
    }
}

enum EnumLazyInitTrigger {
    case entry(enumInit: SymbolID?, companionInit: SymbolID?, blockInit: SymbolID?)
    case companionCall(enumInit: SymbolID)
}

extension LeanParser {
    private static let enumLazyInitTriggersEntry = featureSymbol(
        "kswiftk_lean_batch_enum_lazy_init_triggers", as: LeanBatchCall.EntryPoint.self
    )

    static func enumLazyInitTriggerPlan(
        function: SymbolID,
        isEnumInitializer: Bool,
        triggers: [(index: Int, trigger: EnumLazyInitTrigger)]
    ) -> [(index: Int, initializer: SymbolID)]? {
        guard !triggers.isEmpty else { return [] }

        func word(_ symbol: SymbolID?) -> UInt64 {
            symbol.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? UInt64.max
        }

        var input: [UInt64] = [word(function), isEnumInitializer ? 1 : 0]
        input.reserveCapacity(2 + 5 * triggers.count)
        for (index, trigger) in triggers {
            input.append(UInt64(index))
            switch trigger {
            case let .entry(enumInit, companionInit, blockInit):
                input.append(contentsOf: [0, word(enumInit), word(companionInit), word(blockInit)])
            case let .companionCall(enumInit):
                input.append(contentsOf: [1, word(enumInit), UInt64.max, UInt64.max])
            }
        }

        guard case let .success(output) = LeanBatchCall.invoke(
            enumLazyInitTriggersEntry, input: input, outputCapacity: 4 * triggers.count
        ), output.count.isMultiple(of: 2) else { return nil }

        var insertions: [(index: Int, initializer: SymbolID)] = []
        insertions.reserveCapacity(output.count / 2)
        for offset in stride(from: 0, to: output.count, by: 2) {
            guard let index = Int(exactly: output[offset]),
                  let initializer = UInt32(exactly: output[offset + 1])
            else { return nil }
            insertions.append((index, SymbolID(rawValue: Int32(bitPattern: initializer))))
        }
        return insertions
    }
}

extension LeanParser {
    private static let enumHashCodeBinding = EnumHashCodeScalar(resolve: resolveFeatureSymbol)

    static func shouldEmitEnumHashCode(_ input: EnumHashCodeInput) -> Bool {
        requireLeanResult(enumHashCodeBinding?.call(input)).emit == 1
    }
}

// MARK: - EnumEntryFallback

extension LeanParser {
    static func enumEntryFallbackRanges(_ tokens: [Token]) -> [Range<Int>]? {
        let codes = tokens.map { UInt8(declarationDispatchTokenCode($0.kind).rawValue) }
        guard let result = runScan(EnumEntryFallbackInput(tokens: codes), capacityBoost: tokens.count),
              result.ranges.count.isMultiple(of: 2)
        else {
            return nil
        }

        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(result.ranges.count / 2)
        var previousEnd = 0
        for offset in stride(from: 0, to: result.ranges.count, by: 2) {
            guard let start = Int(exactly: result.ranges[offset]),
                  let end = Int(exactly: result.ranges[offset + 1]),
                  previousEnd < start, start < end, end <= tokens.count
            else {
                return nil
            }
            ranges.append(start ..< end)
            previousEnd = end
        }
        return ranges
    }
}

// MARK: - EnumEntryOverride

extension LeanParser {
    enum EnumEntryOverrideCheck: UInt8 {
        case hasCandidates = 0
        case isFunction = 1
        case hasSourceBackedFunction = 2
        case hasCompleteFunctionIndex = 3
        case hasCompleteOtherMemberIndex = 4
        case hasFunctionNamesake = 5
        case parentIsOverridable = 6
    }

    enum EnumEntryOverrideAction: UInt8 {
        case checkParent = 0
        case checkMemberKind = 1
        case checkSourceBackedFunction = 2
        case checkFunctionIndex = 3
        case checkOtherMemberIndex = 4
        case checkFunctionNamesake = 5
        case reportOverrideNothing = 6
        case reportFinalParent = 7
        case finish = 8
    }

    private static let enumEntryOverrideBinding = EnumEntryOverrideScalar(resolve: resolveFeatureSymbol)

    static func enumEntryOverrideAction(
        after check: EnumEntryOverrideCheck,
        answer: Bool?
    ) -> EnumEntryOverrideAction {
        let encodedAnswer: UInt8 = answer.map { $0 ? 1 : 0 } ?? 2
        let result = enumEntryOverrideBinding?.call(EnumEntryOverrideInput(
            check: check.rawValue,
            answer: encodedAnswer
        ))
        return requireLeanResult(result.flatMap { EnumEntryOverrideAction(rawValue: $0.action) })
    }
}

// MARK: - EnumEntryStorageDecision

enum EnumEntryStorageExpressionKind: UInt8 {
    case other = 0
    case literal = 1
    case unary = 2
}

extension LeanParser {
    static func enumEntryStorageDecision(
        hasVararg: Bool,
        hasMutableStoredProperty: Bool,
        hasNonPrimaryConstructorBinding: Bool,
        hasClassInitBlock: Bool,
        hasEntryInitBlock: Bool,
        hasEnumBodyStoredProperty: Bool,
        hasEntryBodyProperty: Bool,
        hasEntryBodyGetter: Bool,
        expressionShapes: [[EnumEntryStorageExpressionKind]]
    ) -> Bool? {
        var encodedShapes: [UInt8] = []
        for shape in expressionShapes {
            var length = UInt64(exactly: shape.count) ?? .max
            guard length != .max else { return nil }
            for _ in 0 ..< 8 {
                encodedShapes.append(UInt8(truncatingIfNeeded: length))
                length >>= 8
            }
            encodedShapes.append(contentsOf: shape.map(\.rawValue))
        }

        guard let expressionCount = UInt64(exactly: expressionShapes.count),
              let result = runScan(
                  EnumEntryStorageDecisionInput(
                      expressionShapes: encodedShapes,
                      hasVararg: hasVararg,
                      hasMutableStoredProperty: hasMutableStoredProperty,
                      hasNonPrimaryConstructorBinding: hasNonPrimaryConstructorBinding,
                      hasClassInitBlock: hasClassInitBlock,
                      hasEntryInitBlock: hasEntryInitBlock,
                      hasEnumBodyStoredProperty: hasEnumBodyStoredProperty,
                      hasEntryBodyProperty: hasEntryBodyProperty,
                      hasEntryBodyGetter: hasEntryBodyGetter,
                      expressionCount: expressionCount
                  )
              ), result.words.count == 1, result.words[0] <= 1
        else {
            return nil
        }
        return result.words[0] == 1
    }
}

// MARK: - EnumLazyInitGuard

enum EnumLazyInitGuardChoice: Equatable {
    case none
    case enumEnsureInit(SymbolID)
    case localCompanionInit(SymbolID)
    case importedCompanionInit(SymbolID)
    case forwardReferenceMarker(SymbolID)
}

extension LeanParser {
    private static let enumLazyInitGuardBinding: EnumLazyInitGuardDecisionScalar? = {
        EnumLazyInitGuardDecisionScalar(resolve: resolveFeatureSymbol)
    }()

    static func enumLazyInitGuardChoice(
        enumEnsureInit: SymbolID?,
        localCompanionInit: SymbolID?,
        importedCompanionInit: SymbolID?,
        entryMarker: SymbolID?
    ) -> EnumLazyInitGuardChoice? {
        func word(_ symbol: SymbolID?) -> UInt32? {
            symbol.map { UInt32(bitPattern: $0.rawValue) }
        }

        guard let decision = enumLazyInitGuardBinding?.call(EnumLazyInitGuardDecisionInput(
            enumEnsureInit: word(enumEnsureInit),
            localCompanionInit: word(localCompanionInit),
            importedCompanionInit: word(importedCompanionInit),
            entryMarker: word(entryMarker)
        )) else { return nil }

        let symbol = SymbolID(rawValue: Int32(bitPattern: decision.symbol))
        switch decision.route {
        case 0 where decision.symbol == 0:
            return EnumLazyInitGuardChoice.none
        case 1 where symbol == enumEnsureInit:
            return .enumEnsureInit(symbol)
        case 2 where symbol == localCompanionInit:
            return .localCompanionInit(symbol)
        case 3 where symbol == importedCompanionInit:
            return .importedCompanionInit(symbol)
        case 4 where symbol == entryMarker:
            return .forwardReferenceMarker(symbol)
        default:
            return nil
        }
    }
}

// MARK: - EnumStdlibExpansion

enum EnumStdlibExpansionTarget: Equatable {
    case companion
    case enumType
}

enum EnumStdlibExpansionPlan: Equatable {
    case none
    case enumValues
    case enumEntries
    case enumValueOf(target: EnumStdlibExpansionTarget)
}

extension LeanParser {
    private static let enumStdlibExpansionBinding = EnumStdlibExpansionScalar(resolve: resolveFeatureSymbol)

    static func enumStdlibExpansionPlan(_ input: EnumStdlibExpansionInput) -> EnumStdlibExpansionPlan {
        let result = requireLeanResult(enumStdlibExpansionBinding?.call(input))
        switch (result.plan, result.target) {
        case (0, 0): return .none
        case (1, 0): return .enumValues
        case (2, 0): return .enumEntries
        case (3, 1): return .enumValueOf(target: .companion)
        case (3, 2): return .enumValueOf(target: .enumType)
        default:
            preconditionFailure("Lean enum stdlib expansion returned an invalid plan")
        }
    }
}

// MARK: - EnumStringConversion

extension LeanParser {
    typealias EnumStringConversionTarget = LeanBindings.Runtime.EnumStringConversion.Target

    static func enumStringConversionTarget(
        hasClassDispatch: Bool,
        hasDirectOverride: Bool,
        hasBaseDispatch: Bool,
        hasOrdinalFallback: Bool
    ) -> EnumStringConversionTarget {
        let input = EnumStringConversionInput(
            hasClassDispatch: hasClassDispatch,
            hasDirectOverride: hasDirectOverride,
            hasBaseDispatch: hasBaseDispatch,
            hasOrdinalFallback: hasOrdinalFallback
        )
        return requireLeanResult(bindings?.scalars.enumStringConversion.call(input)?.target)
    }
}

// MARK: - ImportedEnumEnsureInit

enum ImportedEnumEnsureInitChoice: Equatable {
    case importedEnsureInit(SymbolID)
    case legacyCompanionInit(SymbolID)
    case none
}

extension LeanParser {
    private static let importedEnumEnsureInitBinding: ImportedEnumEnsureInitScalar? = {
        ImportedEnumEnsureInitScalar(resolve: resolveFeatureSymbol)
    }()

    static func importedEnumEnsureInitChoice(
        enumEnsureInit: SymbolID?,
        companionLazyInit: SymbolID?
    ) -> ImportedEnumEnsureInitChoice? {
        func word(_ symbol: SymbolID?) -> UInt32? {
            symbol.map { UInt32(bitPattern: $0.rawValue) }
        }

        guard let decision = importedEnumEnsureInitBinding?.call(ImportedEnumEnsureInitInput(
            enumEnsureInit: word(enumEnsureInit),
            companionLazyInit: word(companionLazyInit)
        )) else { return nil }

        let symbol = SymbolID(rawValue: Int32(bitPattern: decision.symbol))
        switch decision.route {
        case .none where decision.symbol == 0:
            return ImportedEnumEnsureInitChoice.none
        case .importedEnsureInit where symbol == enumEnsureInit:
            return .importedEnsureInit(symbol)
        case .legacyCompanionInit where symbol == companionLazyInit:
            return .legacyCompanionInit(symbol)
        default:
            return nil
        }
    }
}
