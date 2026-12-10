import Foundation

struct JVMArgumentMappingFacts {
    let contextIndex: Int?
    let parameterIndex: Int?
    let labelParameterIndex: Int?
}

enum JVMArgumentMappingSelection: Equatable {
    case value(Int)
    case vararg(Int)
    case context(Int)
    case invalidContext
    case invalidValue
}

extension LeanParser {
    /// Selects JVM context and value parameter slots in source argument order.
    static func jvmArgumentMappingPlan(
        contextParameterCount: Int,
        valueParameterCount: Int,
        varargIndex: Int?,
        arguments: [JVMArgumentMappingFacts]
    ) -> [JVMArgumentMappingSelection]? {
        guard contextParameterCount >= 0,
              valueParameterCount >= 0,
              arguments.count <= (Int.max - 1) / 2,
              varargIndex.map({ $0 >= 0 && $0 < Int.max }) ?? true
        else { return nil }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(arguments.count * 27)
        for argument in arguments {
            append(argument.contextIndex, to: &bytes)
            append(argument.parameterIndex, to: &bytes)
            append(argument.labelParameterIndex, to: &bytes)
        }

        guard let result = runScan(JVMArgumentMappingPlanInput(
            bytes: bytes,
            contextParameterCount: UInt64(contextParameterCount),
            valueParameterCount: UInt64(valueParameterCount),
            hasVararg: varargIndex == nil ? 0 : 1,
            varargIndexPlusOne: varargIndex.map { UInt64($0 + 1) } ?? 0,
            argumentCount: UInt64(arguments.count)
        )),
              result.words.first == UInt64(arguments.count),
              result.words.count == 1 + arguments.count * 2
        else { return nil }

        var selections: [JVMArgumentMappingSelection] = []
        selections.reserveCapacity(arguments.count)
        for index in arguments.indices {
            let action = result.words[1 + index * 2]
            let target = result.words[2 + index * 2]
            switch action {
            case 0:
                guard target < UInt64(valueParameterCount),
                      varargIndex != Int(target)
                else { return nil }
                selections.append(.value(Int(target)))
            case 1:
                guard target <= UInt64(Int.max),
                      varargIndex == Int(target)
                else { return nil }
                selections.append(.vararg(Int(target)))
            case 2:
                guard target < UInt64(contextParameterCount) else { return nil }
                selections.append(.context(Int(target)))
            case 3:
                selections.append(.invalidContext)
            case 4:
                selections.append(.invalidValue)
            default:
                return nil
            }
        }
        return selections
    }

    private static func append(_ index: Int?, to bytes: inout [UInt8]) {
        bytes.append(index == nil ? 0 : 1)
        let value: UInt64
        if let index, index >= 0 {
            value = UInt64(index)
        } else if index != nil {
            value = UInt64.max
        } else {
            value = 0
        }
        for shift in stride(from: 0, to: 64, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }
}
