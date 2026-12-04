package struct LeanWasmExportPlan {
    package let functions: [(position: Int, name: String)]
    package let entryName: String?
    package let memoryName: String
}

package func selectWasmExportsWithLean(
    names: [String],
    isWASI: Bool,
    hasEntry: Bool
) -> LeanWasmExportPlan? {
    let characters = names.map(Array.init)
    var canonicalTokens = Dictionary(uniqueKeysWithValues: (0..<128).map {
        (Character(Unicode.Scalar(UInt8($0))), UInt64($0))
    })
    var tokens: [UInt64] = []
    for name in characters {
        for character in name {
            if character.isLetter || character.isNumber || character == "_" || character == "$" {
                if let ascii = character.asciiValue {
                    tokens.append(UInt64(ascii))
                } else {
                    let token = canonicalTokens[character] ?? UInt64(canonicalTokens.count)
                    canonicalTokens[character] = token
                    tokens.append(token)
                }
            } else {
                tokens.append(0)
            }
        }
        tokens.append(UInt64.max)
    }

    guard let plan = LeanParser.runScan(WasmExportSelectionInput(
        tokens: tokens,
        isWasi: isWASI ? 1 : 0,
        hasEntry: hasEntry ? 1 : 0
    )) else { return nil }

    let entryLength = Int(plan.entryLength)
    let memoryLength = Int(plan.memoryLength)
    let reservedLength = entryLength + memoryLength
    let reserved = plan.words.prefix(reservedLength)
    guard reserved.count == reservedLength, memoryLength > 0,
          hasEntry == (entryLength > 0), reserved.allSatisfy({ $0 < 128 })
    else { return nil }
    let entryName = hasEntry ? String(decoding: reserved.prefix(entryLength).map(UInt8.init), as: UTF8.self) : nil
    let memoryName = String(decoding: reserved.suffix(memoryLength).map(UInt8.init), as: UTF8.self)

    var functions: [(position: Int, name: String)] = []
    var words = plan.words.dropFirst(reservedLength)
    while let position = words.popFirst() {
        guard position < UInt64(characters.count) else { return nil }
        let original = characters[Int(position)]
        guard !original.isEmpty, words.count >= original.count else { return nil }
        let sanitized = zip(original, words.prefix(original.count)).map { character, token in
            token == UInt64(UInt8(ascii: "_")) ? "_" : character
        }
        functions.append((Int(position), String(sanitized)))
        words = words.dropFirst(original.count)
    }
    return LeanWasmExportPlan(functions: functions, entryName: entryName, memoryName: memoryName)
}
