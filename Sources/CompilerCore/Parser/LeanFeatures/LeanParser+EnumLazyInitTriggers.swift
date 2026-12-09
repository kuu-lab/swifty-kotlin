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
