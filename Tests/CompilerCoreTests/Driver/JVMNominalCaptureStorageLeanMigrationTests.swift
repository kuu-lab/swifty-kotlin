import Testing
@testable import CompilerCore

@Suite("JVM nominal capture storage Lean migration")
struct JVMNominalCaptureStorageLeanMigrationTests {
    private typealias Plan = LeanJVMNominalCaptureStoragePlan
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
