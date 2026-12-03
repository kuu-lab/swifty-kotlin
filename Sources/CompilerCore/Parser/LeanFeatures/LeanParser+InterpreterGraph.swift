extension LeanParser {
    static func interpreterGraphAnalysis(
        bytes: [UInt8],
        functionCount: Int,
        entryIndex: Int
    ) -> (succeeded: Bool, functionIndex: Int, instructionIndex: Int, reasonCode: Int, aux: Int)? {
        guard let result = runScan(InterpreterGraphInput(
            bytes: bytes,
            functionCount: UInt64(functionCount),
            entryIndex: UInt64(entryIndex)
        )), result.words.count == 5 else { return nil }
        let words = result.words
        guard words.allSatisfy({ $0 <= UInt64(Int.max) }) else { return nil }
        return (
            succeeded: words[0] == 1,
            functionIndex: Int(words[1]),
            instructionIndex: Int(words[2]),
            reasonCode: Int(words[3]),
            aux: Int(words[4])
        )
    }
}
