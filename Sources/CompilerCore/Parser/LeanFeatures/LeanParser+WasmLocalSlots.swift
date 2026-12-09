import Foundation

package struct LeanWasmLocalSlotPlan {
    package let localByExpression: [Int32: Int]
    package let scratchLocal: Int
    package let nextLocal: Int
}

extension LeanParser {
    static func wasmLocalSlots(
        parameterCount: Int,
        bodyCount: Int,
        allowReuse: Bool,
        definitions: [(expression: Int32, position: Int)],
        uses: [(expression: Int32, position: Int)],
        boundaries: [Int],
        loops: [(open: Int, close: Int)]
    ) -> LeanWasmLocalSlotPlan? {
        guard parameterCount >= 0, bodyCount >= 0,
              definitions.allSatisfy({ $0.expression >= 0 && $0.position >= 0 }),
              uses.allSatisfy({ $0.expression >= 0 && $0.position >= 0 }),
              boundaries.allSatisfy({ $0 >= 0 }),
              loops.allSatisfy({ $0.open >= 0 && $0.close >= 0 })
        else { return nil }

        var input: [UInt64] = [UInt64(parameterCount), UInt64(bodyCount), allowReuse ? 1 : 0]
        input.append(UInt64(definitions.count))
        for event in definitions {
            input.append(UInt64(UInt32(bitPattern: event.expression)))
            input.append(UInt64(event.position))
        }
        input.append(UInt64(uses.count))
        for event in uses {
            input.append(UInt64(UInt32(bitPattern: event.expression)))
            input.append(UInt64(event.position))
        }
        input.append(UInt64(boundaries.count))
        input.append(contentsOf: boundaries.map(UInt64.init))
        input.append(UInt64(loops.count))
        for loop in loops {
            input.append(UInt64(loop.open))
            input.append(UInt64(loop.close))
        }

        let outputCapacity = definitions.count * 2 + 3
        guard let result = runScan(
            WasmLocalSlotsInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0, result.output.count >= 3, result.output.count <= outputCapacity else { return nil }
        let output = result.output

        let assignmentCount = Int(output[0])
        guard assignmentCount <= definitions.count, 1 + assignmentCount * 2 + 2 == output.count else { return nil }
        var localByExpression: [Int32: Int] = [:]
        var offset = 1
        for _ in 0..<assignmentCount {
            let expression = Int32(bitPattern: UInt32(output[offset]))
            let local = Int(output[offset + 1])
            guard local >= parameterCount else { return nil }
            localByExpression[expression] = local
            offset += 2
        }
        let scratchLocal = Int(output[offset])
        let nextLocal = Int(output[offset + 1])
        guard scratchLocal >= parameterCount, nextLocal == scratchLocal + 8 else { return nil }
        return LeanWasmLocalSlotPlan(
            localByExpression: localByExpression,
            scratchLocal: scratchLocal,
            nextLocal: nextLocal
        )
    }
}

package func planWasmLocalSlotsWithLean(
    parameterCount: Int,
    bodyCount: Int,
    allowReuse: Bool,
    definitions: [(expression: Int32, position: Int)],
    uses: [(expression: Int32, position: Int)],
    boundaries: [Int],
    loops: [(open: Int, close: Int)]
) -> LeanWasmLocalSlotPlan? {
    LeanParser.wasmLocalSlots(
        parameterCount: parameterCount,
        bodyCount: bodyCount,
        allowReuse: allowReuse,
        definitions: definitions,
        uses: uses,
        boundaries: boundaries,
        loops: loops
    )
}
