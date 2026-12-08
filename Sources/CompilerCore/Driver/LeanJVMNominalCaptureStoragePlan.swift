struct LeanJVMNominalCaptureStoragePlan {
    enum CandidateKind: UInt64 {
        case local = 0
        case valueParameter = 1
        case other = 2
    }

    enum Storage: UInt64 {
        case direct = 0
        case delegatedObjectArray = 1
        case elementArrayCell = 2
    }

    struct Facts: Equatable {
        let hasSymbolInfo: Bool
        let kind: CandidateKind
        let hasCapturedLocalType: Bool
        let hasPropertyType: Bool
        let elementIsUnit: Bool
        let mutable: Bool
        let delegated: Bool
        let contractInitialized: Bool
        let semanticIsFunctionType: Bool
        let lateinit: Bool
    }

    struct Row: Equatable {
        let included: Bool
        let captureIndex: Int
        let storage: Storage
        let boxesUnit: Bool
        let mutable: Bool
        let deferredInitialization: Bool
        let attachesFunctionType: Bool
        let attachesDelegateSymbol: Bool
        let attachesLateName: Bool
        let usesCapturedLocalType: Bool
    }

    private static let inputWidth = 10
    private static let outputWidth = 10

    static func plan(_ candidates: [Facts]) -> [Row] {
        var words: [UInt64] = []
        for candidate in candidates {
            words.append(candidate.hasSymbolInfo ? 1 : 0)
            words.append(candidate.kind.rawValue)
            words.append(candidate.hasCapturedLocalType ? 1 : 0)
            words.append(candidate.hasPropertyType ? 1 : 0)
            words.append(candidate.elementIsUnit ? 1 : 0)
            words.append(candidate.mutable ? 1 : 0)
            words.append(candidate.delegated ? 1 : 0)
            words.append(candidate.contractInitialized ? 1 : 0)
            words.append(candidate.semanticIsFunctionType ? 1 : 0)
            words.append(candidate.lateinit ? 1 : 0)
        }
        let result = requireLeanResult(LeanParser.runScan(JVMNominalCaptureStorageInput(words: words)))
        precondition(result.valid == 1, "Lean JVM nominal capture planner rejected its input encoding")
        precondition(result.rows.count == candidates.count * outputWidth, "Lean JVM nominal capture planner returned an incomplete layout")
        return (0 ..< candidates.count).map { index in
            let offset = index * outputWidth
            let storage = requireLeanResult(Storage(rawValue: result.rows[offset + 2]))
            return Row(
                included: result.rows[offset + 0] == 1,
                captureIndex: Int(result.rows[offset + 1]),
                storage: storage,
                boxesUnit: result.rows[offset + 3] == 1,
                mutable: result.rows[offset + 4] == 1,
                deferredInitialization: result.rows[offset + 5] == 1,
                attachesFunctionType: result.rows[offset + 6] == 1,
                attachesDelegateSymbol: result.rows[offset + 7] == 1,
                attachesLateName: result.rows[offset + 8] == 1,
                usesCapturedLocalType: result.rows[offset + 9] == 1
            )
        }
    }

    static func storageTypes(element: JVMValueType, storage: Storage) -> (field: JVMValueType, cell: JVMValueType?) {
        switch storage {
        case .direct:
            return (element, nil)
        case .delegatedObjectArray:
            let type = JVMValueType.reference("[Ljava/lang/Object;", nullable: false)
            return (type, type)
        case .elementArrayCell:
            let type = JVMValueType.reference("[" + element.descriptor, nullable: false)
            return (type, type)
        }
    }
}
