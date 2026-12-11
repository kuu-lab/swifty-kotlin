import Foundation

package enum LeanWasmBoxUnboxFamily: UInt64 {
    case none = 0
    case box = 1
    case unbox = 2
}

package struct LeanWasmBoxUnboxClassification: Equatable {
    package let family: LeanWasmBoxUnboxFamily
    package let helper: String?
}

extension LeanParser {
    private static let wasmBoxUnboxEntry = featureSymbol(
        "kswiftk_lean_parser_wasm_box_unbox_classify", as: WordPlan.self
    )

    /// Runs the Lean Wasm box/unbox family classifier and helper selector.
    /// The wire format is documented in `WasmBoxUnboxFFI.lean`.
    static func wasmBoxUnboxClassification(_ name: String) -> LeanWasmBoxUnboxClassification? {
        guard let entry = wasmBoxUnboxEntry else { return nil }

        let bytes = Array(name.utf8)
        var input = [UInt64(bytes.count)]
        input.append(contentsOf: bytes.map(UInt64.init))

        let maximumHelperByteCount = 64
        let outputCapacity = 2 + maximumHelperByteCount
        var output = Array(repeating: UInt64.max, count: outputCapacity)
        let wordCount = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard wordCount != UInt64.max, wordCount >= 2, Int(wordCount) <= outputCapacity,
              let family = LeanWasmBoxUnboxFamily(rawValue: output[0])
        else { return nil }

        let helperByteCount = Int(output[1])
        guard helperByteCount <= maximumHelperByteCount, 2 + helperByteCount == Int(wordCount),
              output[2 ..< (2 + helperByteCount)].allSatisfy({ $0 <= 255 })
        else { return nil }
        let helperBytes = output[2 ..< (2 + helperByteCount)].map { UInt8($0) }
        return LeanWasmBoxUnboxClassification(
            family: family,
            helper: helperBytes.isEmpty ? nil : String(decoding: helperBytes, as: UTF8.self)
        )
    }
}

package func classifyWasmBoxUnboxNameWithLean(_ name: String) -> LeanWasmBoxUnboxClassification? {
    LeanParser.wasmBoxUnboxClassification(name)
}
