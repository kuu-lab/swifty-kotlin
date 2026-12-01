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

    static func fallbackFailureIndices(in body: [KIRInstruction], inlineOnly: Bool, limit: Int) -> [Int] {
        guard limit > 0 else { return [] }
        let defined = Set(body.compactMap { instruction -> Int32? in
            if case let .label(id) = instruction { return id }
            return nil
        })
        var seen: Set<Int32> = []
        var failures: [Int] = []
        for (index, instruction) in body.enumerated() {
            switch instruction {
            case let .label(id):
                if !seen.insert(id).inserted { failures.append(index) }
            case let .jump(target):
                let external = inlineOnly && target != Int32.min && KIRExternalLoopJump.label(for: target) != nil
                if !external, !defined.contains(target) { failures.append(index) }
            case let .jumpIfEqual(_, _, target), let .jumpIfNotNull(_, target):
                if !defined.contains(target) { failures.append(index) }
            default:
                break
            }
            if failures.count == limit { break }
        }
        return failures
    }
}
