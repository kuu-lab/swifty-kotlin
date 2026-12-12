extension LeanParser {
    static func leadingCoroutineCaptureCount(name: String, parameters: [KIRParameter]) -> Int {
        var words = name.utf8.map(UInt64.init)
        let nameByteCount = words.count
        words.reserveCapacity(nameByteCount + parameters.count)
        for parameter in parameters {
            words.append(UInt64(bitPattern: Int64(parameter.symbol.rawValue)))
        }
        let input = CoroutineCapturePrefixInput(
            words: words,
            nameByteCount: UInt64(nameByteCount),
            valueBase: UInt64(bitPattern: LambdaLowerer.valueParameterSymbolBase),
            captureBase: UInt64(bitPattern: LambdaLowerer.captureParameterSymbolBase),
            stride: UInt64(LambdaLowerer.lambdaParameterSymbolStride)
        )
        guard let result = runScan(input), result.count <= UInt64(parameters.count) else {
            preconditionFailure("Lean coroutine capture prefix is unavailable")
        }
        return Int(result.count)
    }
}
