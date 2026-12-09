import Foundation

struct ArgumentMappingOutcome {
    let status: Int  // 0 failure, 1 missing, 2 success
    let missingPlusOne: Int
    let contextMapping: [(arg: Int, param: Int)]
    let valueMapping: [(arg: Int, param: Int)]

    var contextArgumentsByIndex: [Int: Int] {
        Dictionary(uniqueKeysWithValues: contextMapping.map { ($0.arg, $0.param) })
    }
}

extension LeanParser {
    private static let argumentMappingEntry = featureSymbol("kswiftk_lean_parser_argument_mapping", as: ArgumentMappingPlan.self)

    private typealias ArgumentMappingPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    static func argumentMapping(
        parameterCount: Int,
        argumentCount: Int,
        contextNames: [UInt64],
        contextOnly: Bool = false,
        body: [UInt64]
    ) -> ArgumentMappingOutcome? {
        guard let call = argumentMappingEntry else { return nil }
        var input: [UInt64] = [UInt64(parameterCount), UInt64(argumentCount), UInt64(contextNames.count), contextOnly ? 1 : 0]
        input.append(contentsOf: contextNames)
        input.append(contentsOf: body)
        var output = Array(repeating: UInt64.max, count: 4 + 2 * argumentCount)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count >= 4, count <= UInt64(output.count) else { return nil }
        let status = Int(output[0])
        let missingPlusOne = Int(output[1])
        let ctxCount = Int(output[2])
        var index = 3
        var ctxMapping: [(arg: Int, param: Int)] = []
        for _ in 0 ..< ctxCount {
            guard index + 1 < Int(count) else { return nil }
            ctxMapping.append((Int(output[index]), Int(output[index + 1])))
            index += 2
        }
        guard index < Int(count) else { return nil }
        let valueCount = Int(output[index])
        index += 1
        var valueMapping: [(arg: Int, param: Int)] = []
        for _ in 0 ..< valueCount {
            guard index + 1 < Int(count) else { return nil }
            valueMapping.append((Int(output[index]), Int(output[index + 1])))
            index += 2
        }
        guard index == Int(count) else { return nil }
        return ArgumentMappingOutcome(status: status, missingPlusOne: missingPlusOne, contextMapping: ctxMapping, valueMapping: valueMapping)
    }

    private static let callableValueOrderEntry = featureSymbol("kswiftk_lean_parser_callable_value_order", as: ArgumentMappingPlan.self)

    static func callableValueArgumentOrder(
        parameterCount: Int,
        mappingCount: Int,
        argumentTargets: [UInt64]
    ) -> [Int]? {
        let call = requireLeanResult(callableValueOrderEntry)
        let input = [UInt64(parameterCount), UInt64(mappingCount)] + argumentTargets
        var order = [UInt64](repeating: 0, count: argumentTargets.count)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            order.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress, outputBuffer.count)
            }
        }
        guard count != 0 else { return nil }
        precondition(count == UInt64(order.count) && order.allSatisfy { $0 < count })
        return order.map(Int.init)
    }
}
