import Foundation

enum LeanJVMStringFormatPlan {
    enum Step: Equatable {
        case evaluateReceiver
        case evaluateFormat
        case evaluateValue(Int)
        case evaluateSpread(Int)
        case snapshotSpread(Int)
        case packObjectArray
        case callJDKFormat
    }

    enum Decision: Equatable {
        case notApplicable
        case applicable([Step])
    }

    private static func word(_ id: InternedString?) -> UInt64 {
        guard let id, id.rawValue >= 0 else { return UInt64.max }
        return UInt64(UInt32(bitPattern: id.rawValue))
    }

    static func decision(
        symbolName: InternedString,
        parentFQName: [InternedString],
        argumentCount: Int,
        hasReceiver: Bool,
        spreadFlags: [Bool],
        knownNames: KnownCompilerNames
    ) -> Decision? {
        guard argumentCount >= 0, spreadFlags.count == max(0, argumentCount - 1) else { return nil }
        func segment(_ index: Int) -> InternedString? {
            parentFQName.indices.contains(index) ? parentFQName[index] : nil
        }
        guard let result = LeanParser.jvmStringFormat(JVMStringFormatInput(
            spreadFlags: spreadFlags.map { UInt64($0 ? 1 : 0) },
            symbolName: word(symbolName),
            formatName: word(knownNames.format),
            parentSegmentCount: UInt64(parentFQName.count),
            parentFirst: word(segment(0)),
            parentSecond: word(segment(1)),
            parentThird: word(segment(2)),
            kotlinName: word(knownNames.kotlin),
            stringName: word(knownNames.string),
            companionName: word(knownNames.companion),
            argumentCount: UInt64(argumentCount),
            hasReceiver: hasReceiver ? 1 : 0
        )) else { return nil }
        return decode(result, spreadCount: spreadFlags.count)
    }

    private static func decode(_ result: JVMStringFormatResult, spreadCount: Int) -> Decision? {
        guard let status = result.words.first else { return nil }
        if status == 0 {
            return result.words.count == 1 ? .notApplicable : nil
        }
        guard status == 1, result.words.count >= 2,
              let stepCount = Int(exactly: result.words[1])
        else { return nil }
        let encodedStepWords = result.words.count - 2
        guard encodedStepWords % 2 == 0, stepCount == encodedStepWords / 2 else { return nil }

        var steps: [Step] = []
        steps.reserveCapacity(stepCount)
        for position in 0 ..< stepCount {
            let offset = 2 + position * 2
            let tag = result.words[offset]
            guard let index = Int(exactly: result.words[offset + 1]) else { return nil }
            switch tag {
            case 1 where index == 0:
                steps.append(.evaluateReceiver)
            case 2 where index == 0:
                steps.append(.evaluateFormat)
            case 3 where index < spreadCount:
                steps.append(.evaluateValue(index))
            case 4 where index < spreadCount:
                steps.append(.evaluateSpread(index))
            case 5 where index < spreadCount:
                steps.append(.snapshotSpread(index))
            case 6 where index == 0:
                steps.append(.packObjectArray)
            case 7 where index == 0:
                steps.append(.callJDKFormat)
            default:
                return nil
            }
        }
        return .applicable(steps)
    }
}
