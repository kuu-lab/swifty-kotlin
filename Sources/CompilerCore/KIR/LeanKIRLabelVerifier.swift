enum LeanKIRLabelVerifier {
    static func leanFailureIndices(in body: [KIRInstruction], inlineOnly: Bool, limit: Int) -> [Int]? {
        guard limit > 0 else { return [] }
        var input: [UInt64] = [inlineOnly ? 1 : 0, UInt64(limit)]
        for (index, instruction) in body.enumerated() {
            let kind: UInt64
            let target: Int32
            switch instruction {
            case let .label(id): (kind, target) = (0, id)
            case let .jump(id): (kind, target) = (1, id)
            case let .jumpIfEqual(_, _, id), let .jumpIfNotNull(_, id): (kind, target) = (2, id)
            default: continue
            }
            input.append(UInt64(index))
            input.append(kind)
            input.append(UInt64(UInt32(bitPattern: target)))
        }
        guard input.count > 2 else { return [] }
        return LeanParser.kirLabelFailureIndices(input, limit: limit, bodyCount: body.count)
    }
}
