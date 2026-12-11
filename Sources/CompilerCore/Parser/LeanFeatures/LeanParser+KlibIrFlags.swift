extension LeanParser {
    static func klibIrFlags(raw: UInt64) -> KlibIrFlagsResult? {
        runWordBatch([KlibIrFlagsInput(raw: raw)])?.first
    }
}
