extension LeanParser {
    private static let jvmAnnotationProxyOrderEntry = featureSymbol(
        "kswiftk_lean_parser_jvm_annotation_proxy_order", as: WordPlan.self
    )

    static func jvmAnnotationProxyMemberOrder(defaultedNames: [String?]) -> [Int]? {
        guard !defaultedNames.isEmpty else { return [] }
        guard let plan = jvmAnnotationProxyOrderEntry else { return nil }
        var input = [UInt64(defaultedNames.count)]
        for name in defaultedNames {
            if let name {
                input.append(UInt64(name.utf16.count) + 1)
                input.append(contentsOf: name.utf16.lazy.map(UInt64.init))
            } else {
                input.append(0)
            }
        }
        let count = defaultedNames.count
        var output = [UInt64](repeating: 0, count: count)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                plan(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written == UInt64(count), output.allSatisfy({ $0 < UInt64(count) }) else { return nil }
        return output.map(Int.init)
    }
}
