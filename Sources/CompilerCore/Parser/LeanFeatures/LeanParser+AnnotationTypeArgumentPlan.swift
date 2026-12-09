import Foundation

struct LeanAnnotationTypeArgumentDecision {
    enum Action {
        case skip
        case invalid
        case resolve
    }

    let action: Action
    let range: SourceRange?
}

struct LeanAnnotationTypeArgumentPlan {
    let expectedCount: Int
    let hasArityMismatch: Bool
    let lessThanRange: SourceRange
    let arguments: [LeanAnnotationTypeArgumentDecision]
}

extension LeanParser {
    /// Builds the annotation type-argument diagnostics and resolution plan in Lean.
    static func annotationTypeArgumentPlan(
        isTypeAlias: Bool,
        aliasParameterCount: Int,
        nominalParameterCount: Int,
        lessThanRange: SourceRange,
        arguments: [(variance: UInt8, bodyState: UInt8, isSingleStar: Bool, range: SourceRange?)]
    ) -> LeanAnnotationTypeArgumentPlan? {
        guard aliasParameterCount >= 0,
              nominalParameterCount >= 0,
              lessThanRange.start.offset >= 0,
              lessThanRange.end.offset >= lessThanRange.start.offset,
              arguments.count <= (Int.max - 5) / 4
        else { return nil }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(arguments.count * 20)
        for argument in arguments {
            guard argument.variance <= 2,
                  argument.bodyState <= 3,
                  argument.range.map({
                      $0.start.file == lessThanRange.start.file
                          && $0.end.file == lessThanRange.start.file
                          && $0.start.offset >= 0
                          && $0.end.offset >= $0.start.offset
                  }) ?? true
            else { return nil }

            bytes.append(argument.variance)
            bytes.append(argument.bodyState)
            bytes.append(argument.isSingleStar ? 1 : 0)
            bytes.append(argument.range == nil ? 0 : 1)
            appendLittleEndian(UInt64(argument.range?.start.offset ?? 0), to: &bytes)
            appendLittleEndian(UInt64(argument.range?.end.offset ?? 0), to: &bytes)
        }

        guard let result = runScan(AnnotationTypeArgumentPlanInput(
            bytes: bytes,
            constructorKind: isTypeAlias ? 1 : 0,
            aliasParameterCount: UInt64(aliasParameterCount),
            nominalParameterCount: UInt64(nominalParameterCount),
            lessThanStart: UInt64(lessThanRange.start.offset),
            lessThanEnd: UInt64(lessThanRange.end.offset),
            argumentCount: UInt64(arguments.count)
        ), capacityBoost: arguments.count * 2 + 5),
              let expectedCountWord = result.words.first,
              expectedCountWord <= UInt64(Int.max),
              result.words.count == 5 + arguments.count * 4,
              result.words[1] <= 1,
              result.words[2] == UInt64(lessThanRange.start.offset),
              result.words[3] == UInt64(lessThanRange.end.offset),
              result.words[4] == UInt64(arguments.count)
        else { return nil }

        var decisions: [LeanAnnotationTypeArgumentDecision] = []
        decisions.reserveCapacity(arguments.count)
        for index in arguments.indices {
            let offset = 5 + index * 4
            let action: LeanAnnotationTypeArgumentDecision.Action
            switch result.words[offset] {
            case 0: action = .skip
            case 1: action = .invalid
            case 2: action = .resolve
            default: return nil
            }

            let hasRangeWord = result.words[offset + 1]
            let rangeStart = result.words[offset + 2]
            let rangeEnd = result.words[offset + 3]
            guard hasRangeWord <= 1,
                  rangeStart <= UInt64(Int.max),
                  rangeEnd <= UInt64(Int.max),
                  rangeStart <= rangeEnd
            else { return nil }
            let inputRange = arguments[index].range
            guard (hasRangeWord == 1) == (inputRange != nil),
                  rangeStart == UInt64(inputRange?.start.offset ?? 0),
                  rangeEnd == UInt64(inputRange?.end.offset ?? 0)
            else { return nil }
            let range = inputRange.map {
                SourceRange(
                    start: SourceLocation(file: $0.start.file, offset: Int(rangeStart)),
                    end: SourceLocation(file: $0.start.file, offset: Int(rangeEnd))
                )
            }
            decisions.append(LeanAnnotationTypeArgumentDecision(action: action, range: range))
        }

        return LeanAnnotationTypeArgumentPlan(
            expectedCount: Int(expectedCountWord),
            hasArityMismatch: result.words[1] == 1,
            lessThanRange: lessThanRange,
            arguments: decisions
        )
    }

    private static func appendLittleEndian(_ value: UInt64, to bytes: inout [UInt8]) {
        for shift in stride(from: 0, to: 64, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }
}
