package enum LeanLSPHoverMarkdown {
    package static func render(symbolName: String?, kindLabel: String?, typeName: String?) -> String? {
        let name = symbolName.map { Array($0.utf8) }
        let kind = kindLabel.map { Array($0.utf8) }
        let type = typeName.map { Array($0.utf8) }
        let bytes = (name ?? []) + (kind ?? []) + (type ?? [])
        let input = LSPHoverMarkdownInput(
            bytes: bytes,
            nameLength: name.map { UInt64($0.count) },
            kindLength: kind.map { UInt64($0.count) },
            typeLength: type.map { UInt64($0.count) }
        )
        let result = requireLeanResult(LeanParser.runScan(input, capacityBoost: bytes.count))
        guard result.present else { return nil }
        return String(decoding: result.markdown.map(UInt8.init), as: UTF8.self)
    }
}
