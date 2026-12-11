import Foundation

struct JVMAnnotationArgumentMappingFact: Equatable {
    let boundParameterIndex: Int?
    let isSpread: Bool
}

enum JVMAnnotationArgumentMappingInvalidReason: UInt64, Equatable {
    case spread = 1
    case outOfRange = 2
    case duplicate = 3
    case missingSymbol = 4
}

enum JVMAnnotationArgumentMappingRow: Equatable {
    case valid(Int)
    case invalid(parameter: Int, reason: JVMAnnotationArgumentMappingInvalidReason)
}

struct JVMAnnotationArgumentMappingPlan: Equatable {
    let complete: Bool
    let rows: [JVMAnnotationArgumentMappingRow]
}

extension LeanParser {
    /// Plans JVM annotation-constructor argument targets in source order. The
    /// Lean result contains the valid prefix plus at most one final invalid
    /// row, matching the production guard's first failure.
    static func jvmAnnotationArgumentMapping(
        parameterSymbolPresent: [Bool],
        arguments: [JVMAnnotationArgumentMappingFact]
    ) -> JVMAnnotationArgumentMappingPlan? {
        var words: [UInt64] = parameterSymbolPresent.map { $0 ? 1 : 0 }
        words.reserveCapacity(parameterSymbolPresent.count + arguments.count * 3)
        for argument in arguments {
            if let bound = argument.boundParameterIndex {
                guard let encoded = UInt64(exactly: bound) else { return nil }
                words.append(1)
                words.append(encoded)
            } else {
                words.append(0)
                words.append(0)
            }
            words.append(argument.isSpread ? 1 : 0)
        }

        guard let result = runScan(JVMAnnotationArgumentMappingInput(
            words: words,
            argumentCount: UInt64(arguments.count),
            valueParameterCount: UInt64(parameterSymbolPresent.count)
        )) else { return nil }
        return decodeJVMAnnotationArgumentMapping(
            result.words,
            argumentCount: arguments.count,
            parameterCount: parameterSymbolPresent.count
        )
    }

    private static func decodeJVMAnnotationArgumentMapping(
        _ output: [UInt64],
        argumentCount: Int,
        parameterCount: Int
    ) -> JVMAnnotationArgumentMappingPlan? {
        guard output.count >= 2 else { return nil }
        let completeWord = output[0]
        guard completeWord == 0 || completeWord == 1,
              let rowCount = Int(exactly: output[1]),
              rowCount <= argumentCount,
              output.count == 2 + rowCount * 3
        else { return nil }

        var rows: [JVMAnnotationArgumentMappingRow] = []
        rows.reserveCapacity(rowCount)
        for rowIndex in 0 ..< rowCount {
            let base = 2 + rowIndex * 3
            let validWord = output[base]
            guard validWord == 0 || validWord == 1,
                  let parameter = Int(exactly: output[base + 1])
            else { return nil }
            if validWord == 1 {
                guard output[base + 2] == 0, parameter < parameterCount else { return nil }
                rows.append(.valid(parameter))
            } else {
                guard rowIndex == rowCount - 1,
                      let reason = JVMAnnotationArgumentMappingInvalidReason(rawValue: output[base + 2])
                else { return nil }
                rows.append(.invalid(parameter: parameter, reason: reason))
            }
        }

        let complete = completeWord == 1
        if complete {
            guard rowCount == argumentCount, rows.allSatisfy({ row in
                if case .valid = row { return true }
                return false
            })
            else { return nil }
        } else {
            guard rowCount > 0, let last = rows.last, case .invalid = last else { return nil }
        }
        return JVMAnnotationArgumentMappingPlan(complete: complete, rows: rows)
    }
}
