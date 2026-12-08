import Testing
@testable import CompilerCore

@Suite("JVM nominal capture storage Lean migration")
struct JVMNominalCaptureStorageLeanMigrationTests {
    private typealias Plan = LeanJVMNominalCaptureStoragePlan
    private typealias Facts = Plan.Facts
    private typealias Row = Plan.Row

    private func legacy(_ candidates: [Facts]) -> [Row] {
        var rows: [Row] = []
        var nextIndex = 0
        for candidate in candidates {
            let eligible = candidate.hasSymbolInfo
                && candidate.kind != .other
                && (candidate.hasCapturedLocalType || candidate.hasPropertyType)
            guard eligible else {
                rows.append(Row(
                    included: false,
                    captureIndex: nextIndex,
                    storage: .direct,
                    boxesUnit: false,
                    mutable: false,
                    deferredInitialization: false,
                    attachesFunctionType: false,
                    attachesDelegateSymbol: false,
                    attachesLateName: false,
                    usesCapturedLocalType: false
                ))
                continue
            }
            let deferred = !candidate.mutable && candidate.contractInitialized
            let storage: Plan.Storage
            if candidate.delegated {
                storage = .delegatedObjectArray
            } else if candidate.mutable || deferred {
                storage = .elementArrayCell
            } else {
                storage = .direct
            }
            rows.append(Row(
                included: true,
                captureIndex: nextIndex,
                storage: storage,
                boxesUnit: candidate.elementIsUnit,
                mutable: candidate.mutable,
                deferredInitialization: deferred,
                attachesFunctionType: candidate.semanticIsFunctionType,
                attachesDelegateSymbol: candidate.delegated,
                attachesLateName: candidate.lateinit,
                usesCapturedLocalType: candidate.hasCapturedLocalType
            ))
            nextIndex += 1
        }
        return rows
    }

    @Test("Lean layout matches the production capture matrix")
    func productionMatrixParity() {
        var candidates: [Facts] = []
        for hasInfo in [false, true] {
            for kind in [Plan.CandidateKind.local, .valueParameter, .other] {
                for types in [(false, false), (true, false), (false, true)] {
                    for elementIsUnit in [false, true] {
                        for mutable in [false, true] {
                            for delegated in [false, true] {
                                for contractInitialized in [false, true] {
                                    for semanticIsFunctionType in [false, true] {
                                        for lateinit in [false, true] {
                                            candidates.append(Facts(
                                                hasSymbolInfo: hasInfo,
                                                kind: kind,
                                                hasCapturedLocalType: types.0,
                                                hasPropertyType: types.1,
                                                elementIsUnit: elementIsUnit,
                                                mutable: mutable,
                                                delegated: delegated,
                                                contractInitialized: contractInitialized,
                                                semanticIsFunctionType: semanticIsFunctionType,
                                                lateinit: lateinit
                                            ))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        let actual = Plan.plan(candidates)
        #expect(actual == legacy(candidates))
        let includedIndices = actual.filter(\.included).map(\.captureIndex)
        #expect(includedIndices == Array(0 ..< includedIndices.count))
    }

    @Test("Storage materialization preserves JVM descriptors")
    func storageMaterialization() {
        let objectArray = JVMValueType.reference("[Ljava/lang/Object;", nullable: false)
        let direct = Plan.storageTypes(element: .int, storage: .direct)
        #expect(direct.field == .int)
        #expect(direct.cell == nil)

        let delegated = Plan.storageTypes(element: .int, storage: .delegatedObjectArray)
        #expect(delegated.field == objectArray)
        #expect(delegated.cell == objectArray)

        let unit = JVMValueType.reference("kotlin/Unit", nullable: false)
        let cell = Plan.storageTypes(element: unit, storage: .elementArrayCell)
        #expect(cell.field == .reference("[Lkotlin/Unit;", nullable: false))
        #expect(cell.cell == .reference("[Lkotlin/Unit;", nullable: false))
    }

    @Test("Invalid boolean encodings are rejected by the typed bridge")
    func invalidEncodingIsRejected() {
        var words = Array<UInt64>(repeating: 0, count: 10)
        words[1] = 0
        words[2] = 1
        words[5] = 7
        let result = LeanParser.runScan(JVMNominalCaptureStorageInput(words: words))
        #expect(result?.valid == 0)
        #expect(result?.rows.isEmpty == true)
    }
}
