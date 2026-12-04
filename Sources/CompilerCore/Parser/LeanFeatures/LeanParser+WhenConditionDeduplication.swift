extension LeanParser {
    static func whenConditionKey(words: [UInt64]) -> [UInt64] {
        requireLeanResult(runScan(WhenConditionDeduplicationInput(
            words: words, deduplicate: false, equalityKind: 0
        ))).words
    }

    static func whenConditionKeepMask(words: [UInt64], equalityKind: UInt64) -> [UInt64] {
        requireLeanResult(runScan(WhenConditionDeduplicationInput(
            words: words, deduplicate: true, equalityKind: equalityKind
        ))).words
    }
}
