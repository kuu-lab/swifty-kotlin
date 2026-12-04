import Foundation

package struct LeanWasmTableRegistration {
    package let slot: Int
    package let tableFunctions: [Int]
}

extension LeanParser {
    private static let wasmTableSlotsEntry = featureSymbol(
        "kswiftk_lean_parser_wasm_table_slots", as: WordPlan.self
    )

    /// Runs the Lean Wasm table-slot registrar. Input and output layouts are
    /// documented in `WasmTableSlotsFFI.lean`.
    static func wasmTableSlot(tableFunctions: [Int], functionIndex: Int) -> LeanWasmTableRegistration? {
        guard let entry = wasmTableSlotsEntry,
              tableFunctions.allSatisfy({ $0 >= 0 }), functionIndex >= 0
        else { return nil }

        var input = [UInt64(tableFunctions.count)]
        input.append(contentsOf: tableFunctions.map(UInt64.init))
        input.append(UInt64(functionIndex))

        let outputCapacity = tableFunctions.count + 3
        var output = Array(repeating: UInt64.max, count: max(1, outputCapacity))
        let wordCount = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard wordCount != UInt64.max, wordCount >= 2, wordCount <= UInt64(outputCapacity) else { return nil }

        let slot = Int(output[0])
        let newCount = Int(output[1])
        guard 2 + newCount == Int(wordCount),
              newCount == tableFunctions.count || newCount == tableFunctions.count + 1,
              slot >= 0, slot < max(newCount, 1)
        else { return nil }
        let newTable = output[2..<Int(wordCount)].map { Int($0) }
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
