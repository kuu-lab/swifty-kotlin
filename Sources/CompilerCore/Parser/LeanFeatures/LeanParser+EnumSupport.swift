import Foundation

extension LeanParser {
    private static let enumEntriesRewriteBinding = EnumEntriesRewriteScalar(resolve: resolveFeatureSymbol)

    static func isEnumEntriesRewriteEligible(isProperty: Bool, hasEntriesName: Bool, isSynthetic: Bool) -> Bool {
        let input = EnumEntriesRewriteInput(
            isProperty: isProperty ? 1 : 0,
            hasEntriesName: hasEntriesName ? 1 : 0,
            isSynthetic: isSynthetic ? 1 : 0
        )
        return requireLeanResult(enumEntriesRewriteBinding?.call(input)).eligible == 1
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
