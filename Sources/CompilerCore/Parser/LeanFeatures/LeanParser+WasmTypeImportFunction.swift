package enum LeanWasmSectionEncoder {
    package static func types(_ types: [(params: [UInt8], results: [UInt8])]) -> [UInt8]? {
        var words = [UInt64(types.count)]
        for type in types {
            appendBlob(type.params, to: &words)
            appendBlob(type.results, to: &words)
        }
        return encode(section: 1, words: words, capacityBoost: 19 * types.count)
    }

    package static func imports(
        _ imports: [(module: String, name: String, typeIndex: Int)]
    ) -> [UInt8]? {
        var words = [UInt64(imports.count)]
        for entry in imports {
            appendBlob(entry.module.utf8, to: &words)
            appendBlob(entry.name.utf8, to: &words)
            words.append(UInt64(entry.typeIndex))
        }
        return encode(section: 2, words: words, capacityBoost: 28 * imports.count)
    }

    package static func functions(_ indices: [Int]) -> [UInt8]? {
        encode(section: 3, words: indices.map(UInt64.init), capacityBoost: 9 * indices.count)
    }

    private static func appendBlob(_ bytes: some Collection<UInt8>, to words: inout [UInt64]) {
        words.append(UInt64(bytes.count))
        words.append(contentsOf: bytes.lazy.map(UInt64.init))
    }

    private static func encode(section: UInt8, words: [UInt64], capacityBoost: Int) -> [UInt8]? {
        // Each length or index word may expand to ten ULEB bytes, and each type or import adds one tag.
        let input = WasmTypeImportFunctionScanInput(words: words, sectionID: section)
        guard let result = LeanParser.runScan(input, capacityBoost: capacityBoost), result.valid == 1 else {
            return nil
        }
        return result.bytes.map(UInt8.init)
    }
}
