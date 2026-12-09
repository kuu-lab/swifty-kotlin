import Foundation

package struct LeanWasmTableRegistration {
    package let slot: Int
    package let tableFunctions: [Int]
}

extension LeanParser {
    static func wasmTableSlot(tableFunctions: [Int], functionIndex: Int) -> LeanWasmTableRegistration? {
        guard tableFunctions.allSatisfy({ $0 >= 0 }), functionIndex >= 0
        else { return nil }

        var input = [UInt64(tableFunctions.count)]
        input.append(contentsOf: tableFunctions.map(UInt64.init))
        input.append(UInt64(functionIndex))

        let outputCapacity = tableFunctions.count + 3
        guard let result = runScan(
            WasmTableSlotsInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0 else { return nil }

        let slot = Int(result.slot)
        let newCount = Int(result.tableCount)
        guard result.table.count == newCount,
              newCount == tableFunctions.count || newCount == tableFunctions.count + 1,
              slot >= 0, slot < max(newCount, 1)
        else { return nil }
        let newTable = result.table.map { Int($0) }
        guard newTable.allSatisfy({ $0 >= 0 }) else { return nil }
        return LeanWasmTableRegistration(slot: slot, tableFunctions: newTable)
    }
}

package func registerWasmTableSlotWithLean(
    tableFunctions: [Int],
    functionIndex: Int
) -> LeanWasmTableRegistration? {
    LeanParser.wasmTableSlot(tableFunctions: tableFunctions, functionIndex: functionIndex)
}
