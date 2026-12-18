extension LeanParser {
    enum StringTemplateStep {
        case literal(Int)
        case interpolate(Int)
        case empty
        case useFirst
        case concatenate(Int)
    }

    enum StringTemplateConversion: UInt64 {
        case identity
        case nullableString
        case runtime
    }

    static func stringTemplatePlan(_ parts: [StringTemplatePart]) -> [StringTemplateStep]? {
        let kinds: [UInt8] = parts.map {
            switch $0 {
            case .literal: 0
            case .expression: 1
            }
        }
        guard let words = runScan(
            StringTemplateLoweringInput(bytes: kinds), capacityBoost: 4 * kinds.count
        )?.words, words.count.isMultiple(of: 2) else { return nil }

        var steps: [StringTemplateStep] = []
        steps.reserveCapacity(words.count / 2)
        for offset in stride(from: 0, to: words.count, by: 2) {
            let index = words[offset + 1]
            switch words[offset] {
            case 0 where index < UInt64(parts.count): steps.append(.literal(Int(index)))
            case 1 where index < UInt64(parts.count): steps.append(.interpolate(Int(index)))
            case 2: steps.append(.empty)
            case 3: steps.append(.useFirst)
            case 4 where index < UInt64(parts.count): steps.append(.concatenate(Int(index)))
            default: return nil
            }
        }
        return steps
    }

    static func stringTemplateConversion(
        valueType: TypeID?,
        stringType: TypeID,
        types: TypeSystem
    ) -> StringTemplateConversion? {
        let input = StringTemplateConversionInput(
            hasType: valueType != nil,
            exactString: valueType == stringType,
            stringBase: valueType.map { types.makeNonNullable($0) == stringType } ?? false,
            nullable: valueType.map { types.nullability(of: $0) != .nonNull } ?? false
        )
        guard let result = runWordBatch([input])?.first else { return nil }
        return StringTemplateConversion(rawValue: result.kind)
    }
}
