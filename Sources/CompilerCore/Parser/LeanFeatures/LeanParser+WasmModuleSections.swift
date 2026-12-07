extension LeanParser {
    private static let wasmModuleSectionsEntry = featureSymbol(
        "kswiftk_lean_parser_wasm_module_sections", as: WordPlan.self
    )

    static func wasmModuleSections(
        exports: [(name: String, kind: UInt8, index: Int)],
        memoryName: String?,
        tableFunctions: [Int]
    ) -> (exports: [UInt8], elements: [UInt8]?)? {
        guard let encode = wasmModuleSectionsEntry else { return nil }

        var input: [UInt64] = [
            UInt64(exports.count),
            memoryName.map { UInt64($0.utf8.count) } ?? UInt64.max,
            UInt64(tableFunctions.count),
        ]
        let maxULEBSize = 10
        var outputCapacity = 1 + maxULEBSize
        for export in exports {
            let name = export.name.utf8
            input.append(UInt64(name.count))
            input.append(contentsOf: name.lazy.map(UInt64.init))
            input.append(UInt64(export.kind))
            input.append(UInt64(export.index))
            outputCapacity += name.count + 2 * maxULEBSize + 1
        }
        if let name = memoryName?.utf8 {
            input.append(contentsOf: name.lazy.map(UInt64.init))
            outputCapacity += name.count + maxULEBSize + 2
        }
        if !tableFunctions.isEmpty {
            input.append(contentsOf: tableFunctions.lazy.map(UInt64.init))
            outputCapacity += 5 + maxULEBSize * (1 + tableFunctions.count)
        }

        var output = [UInt64](repeating: 0, count: outputCapacity)
        let written = input.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { output in
                encode(input.baseAddress!, input.count, output.baseAddress!, output.count)
            }
        }
        guard written >= 2, written <= UInt64(output.count), output[0] > 0, output[0] < written else {
            return nil
        }
        let elementStart = 1 + Int(output[0])
        let end = Int(written)
        return (
            output[1..<elementStart].map(UInt8.init),
            elementStart == end ? nil : output[elementStart..<end].map(UInt8.init)
        )
    }
}

package func encodeWasmModuleSectionsWithLean(
    exports: [(name: String, kind: UInt8, index: Int)],
    memoryName: String?,
    tableFunctions: [Int]
) -> (exports: [UInt8], elements: [UInt8]?)? {
    LeanParser.wasmModuleSections(exports: exports, memoryName: memoryName, tableFunctions: tableFunctions)
}
