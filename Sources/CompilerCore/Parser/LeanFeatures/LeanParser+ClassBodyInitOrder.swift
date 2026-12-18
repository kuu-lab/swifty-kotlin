enum ClassBodyInitKind: UInt8 {
    case ignored = 0
    case property = 1
    case initBlock = 2
}

extension LeanParser {
    static func classBodyInitOrder(
        kinds: [ClassBodyInitKind],
        constructorPropertyCount: Int
    ) -> [ClassBodyInitMember]? {
        let capacity = kinds.count * 2
        guard let result = runScan(
            ClassBodyInitOrderInput(
                kinds: kinds.map(\.rawValue),
                constructorPropertyCount: UInt64(constructorPropertyCount)
            ),
            capacityBoost: capacity
        ), result.words.count <= capacity, result.words.count.isMultiple(of: 2) else { return nil }

        var order: [ClassBodyInitMember] = []
        order.reserveCapacity(result.words.count / 2)
        for offset in stride(from: 0, to: result.words.count, by: 2) {
            guard let tag = UInt8(exactly: result.words[offset]),
                  let kind = ClassBodyInitKind(rawValue: tag),
                  let index = Int(exactly: result.words[offset + 1]) else { return nil }
            switch kind {
            case .property: order.append(.property(index))
            case .initBlock: order.append(.initBlock(index))
            case .ignored: return nil
            }
        }
        return order
    }
}
