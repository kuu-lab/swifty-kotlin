extension LeanParser {
    private static let wasmStorageSectionsEntry = featureSymbol(
        "kswiftk_lean_batch_wasm_storage_sections", as: LeanBatchCall.EntryPoint.self
    )

    static func wasmStorageSections(
        tableFunctionCount: Int, memoryMinPages: UInt64, globals: [(mutable: Bool, initValue: Int64)]
    ) -> [UInt8]? {
        var input = [UInt64(tableFunctionCount), memoryMinPages]
        input.reserveCapacity(2 + 2 * globals.count)
        for global in globals {
            input.append(global.mutable ? 1 : 0)
            input.append(UInt64(bitPattern: global.initValue))
        }

        // At most 68 bytes for three section headers, both limits and the global count.
        // Each global adds four fixed bytes and at most ten signed LEB128 bytes.
        let capacity = 68 + 14 * globals.count
        let result = LeanBatchCall.invoke(wasmStorageSectionsEntry, input: input, outputCapacity: capacity)
        guard case let .success(bytes) = result else { return nil }
        return bytes.map(UInt8.init)
    }
}

package func encodeWasmStorageSectionsWithLean(
    tableFunctionCount: Int, memoryMinPages: UInt64, globals: [(mutable: Bool, initValue: Int64)]
) -> [UInt8]? {
    LeanParser.wasmStorageSections(
        tableFunctionCount: tableFunctionCount, memoryMinPages: memoryMinPages, globals: globals
    )
}
