extension LeanParser {
    private static func appendParcelSelectionU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    /// Selects a Parcel read/write method. Input and output use the numeric
    /// type/method tags proved in `ParserProofs.ParcelMethodSelection`.
    static func parcelMethodSelection(typeTag: UInt64, isRead: Bool, availabilityBits: UInt64) -> UInt64? {
        var input: [UInt8] = []
        appendParcelSelectionU64(&input, typeTag)
        appendParcelSelectionU64(&input, isRead ? 1 : 0)
        appendParcelSelectionU64(&input, availabilityBits)
        guard let result = runScan(ParcelMethodSelectionInput(bytes: input), capacityBoost: 2),
              result.words.count == 1
        else { return nil }
        return result.words[0]
    }
}
