import Foundation

package struct LeanWasmMemberThunk {
    package let helper: String
    package let arity: Int
}

extension LeanParser {
    private static let wasmMemberThunkEntry = featureSymbol(
        "kswiftk_lean_parser_wasm_member_thunk", as: WordPlan.self
    )

    fileprivate static func wasmMemberThunk(
        fqName: [String], parameterCount: Int?
    ) -> LeanWasmMemberThunk?? {
        guard let entry = wasmMemberThunkEntry else { return nil }

        var input = [parameterCount.map { UInt64($0) + 1 } ?? 0]
        for component in fqName {
            // Swift's String equality uses canonical equivalence even for ASCII table keys.
            let bytes = component.precomposedStringWithCanonicalMapping.utf8
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.map(UInt64.init))
        }

        var output = [UInt64](repeating: 0, count: 64)
        let wordCount = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        if wordCount == 0 { return .some(nil) }
        guard wordCount >= 2, wordCount <= UInt64(output.count),
              let arity = Int(exactly: output[0]), arity > 0
        else { return nil }
        let bytes = output[1..<Int(wordCount)].compactMap(UInt8.init(exactly:))
        guard bytes.count == Int(wordCount) - 1, let helper = String(bytes: bytes, encoding: .utf8) else { return nil }
        return .some(LeanWasmMemberThunk(helper: helper, arity: arity))
    }
}

package func resolveWasmMemberThunkWithLean(fqName: [String], parameterCount: Int?) -> LeanWasmMemberThunk? {
    requireLeanResult(LeanParser.wasmMemberThunk(fqName: fqName, parameterCount: parameterCount))
}
