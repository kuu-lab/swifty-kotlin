import Foundation

extension LeanParser {
    private typealias EnumEntryConstructorInitializationPlan =
        @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> UInt64

    private static let enumEntryConstructorInitializationEntry = featureSymbol(
        "kswiftk_lean_parser_enum_entry_initialization_plan",
        as: EnumEntryConstructorInitializationPlan.self
    )

    static func enumEntryConstructorDefaultEvaluationOrder(
        suppliedParameters: [Bool],
        isVararg: [Bool],
        hasDefault: [Bool]
    ) -> [Int]? {
        let parameterCount = suppliedParameters.count
        guard isVararg.count == parameterCount,
              hasDefault.count == parameterCount,
              parameterCount <= (Int.max - 1) / 3,
              let entry = enumEntryConstructorInitializationEntry
        else { return nil }

        var input = [UInt64(parameterCount)]
        input.reserveCapacity(1 + 3 * parameterCount)
        for index in 0 ..< parameterCount {
            input.append(suppliedParameters[index] ? 1 : 0)
            input.append(isVararg[index] ? 1 : 0)
            input.append(hasDefault[index] ? 1 : 0)
        }
        var output = Array(repeating: UInt64.max, count: parameterCount + 1)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written != UInt64.max,
              written >= 1,
              written <= UInt64(output.count)
        else { return nil }
        guard let count = Int(exactly: output[0]) else { return nil }
        guard count == Int(written) - 1 else { return nil }

        var evaluationOrder: [Int] = []
        evaluationOrder.reserveCapacity(count)
        var previousIndex = -1
        for word in output[1 ..< Int(written)] {
            guard let index = Int(exactly: word),
                  index > previousIndex,
                  index < parameterCount
            else { return nil }
            evaluationOrder.append(index)
            previousIndex = index
        }
        return evaluationOrder
    }
}
