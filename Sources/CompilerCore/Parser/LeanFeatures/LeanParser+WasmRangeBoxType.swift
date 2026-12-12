package func wasmRangeBoxNominalNameWithLean(_ helper: String) -> String {
    guard let result = LeanParser.runScan(WasmRangeBoxTypeInput(helper: Array(helper.utf8))),
          !result.bytes.isEmpty
    else {
        preconditionFailure("Lean Wasm range box classification is unavailable")
    }
    return String(decoding: result.bytes.map(UInt8.init), as: UTF8.self)
}
