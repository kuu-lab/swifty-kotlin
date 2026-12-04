extension LeanParser {
    static func parseMavenCoordinate(_ text: String) -> (group: Substring, artifact: Substring, version: Substring)? {
        // A colon or slash joined to a combining mark is a different Swift Character.
        let characters = text.map { character -> UInt8 in
            switch character {
            case ":": 0x3A
            case "/": 0x2F
            default: 0
            }
        }
        guard let result = runScan(MavenCoordinateInput(characters: characters)) else {
            preconditionFailure("Lean Maven coordinate parser is unavailable")
        }
        guard result.valid else { return nil }

        let firstColon = text.index(text.startIndex, offsetBy: Int(result.firstColon))
        let secondColon = text.index(firstColon, offsetBy: Int(result.secondColon - result.firstColon))
        return (
            text[..<firstColon],
            text[text.index(after: firstColon)..<secondColon],
            text[text.index(after: secondColon)...]
        )
    }
}
