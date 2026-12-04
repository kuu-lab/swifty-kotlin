package func parseCLITargetTriple(_ value: String) -> TargetTriple? {
    let indices = Array(value.indices) + [value.endIndex]
    // The legacy separator is a whole Swift Character. A hyphen with a combining mark is not a separator.
    let graphemes = indices.dropLast().map { value[$0].asciiValue ?? UInt8.max }
    let result = requireLeanResult(LeanParser.runScan(LeanParser.CLITargetTripleInput(graphemes: graphemes)))
    switch result.kind {
    case 0:
        return nil
    case 1:
        return .wasmWASI
    case 2:
        return .wasmJS
    case 3:
        let end = UInt64(graphemes.count)
        precondition(
            result.archEnd < result.vendorEnd && result.vendorEnd < result.osEnd
                && result.versionEnd <= end
                && (result.osEnd < result.versionEnd || (result.osEnd == end && result.versionEnd == end)),
            "Lean returned invalid CLI target triple offsets"
        )
        let archEnd = Int(result.archEnd)
        let vendorEnd = Int(result.vendorEnd)
        let osEnd = Int(result.osEnd)
        let versionEnd = Int(result.versionEnd)
        return TargetTriple(
            arch: String(value[..<indices[archEnd]]),
            vendor: String(value[indices[archEnd + 1] ..< indices[vendorEnd]]),
            os: String(value[indices[vendorEnd + 1] ..< indices[osEnd]]),
            osVersion: osEnd == graphemes.count ? nil : String(value[indices[osEnd + 1] ..< indices[versionEnd]])
        )
    default:
        preconditionFailure("Lean returned an invalid CLI target triple kind")
    }
}
