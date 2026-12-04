import Foundation

package struct LeanWasmLocalSlotPlan {
    package let localByExpression: [Int32: Int]
    package let scratchLocal: Int
    package let nextLocal: Int
}

extension LeanParser {
    private static let wasmLocalSlotsEntry = featureSymbol(
        "kswiftk_lean_parser_wasm_local_slots", as: WordPlan.self
    )

    /// Runs the Lean Wasm local-slot planner. Input and output layouts are
    /// documented in `WasmLocalSlotsFFI.lean`.
    static func wasmLocalSlots(
        parameterCount: Int,
        bodyCount: Int,
        allowReuse: Bool,
        definitions: [(expression: Int32, position: Int)],
        uses: [(expression: Int32, position: Int)],
        boundaries: [Int],
        loops: [(open: Int, close: Int)]
    ) -> LeanWasmLocalSlotPlan? {
        guard let entry = wasmLocalSlotsEntry,
              parameterCount >= 0, bodyCount >= 0,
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
        var output = Array(repeating: UInt64.max, count: max(1, outputCapacity))
        let wordCount = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard wordCount != UInt64.max, wordCount >= 3, wordCount <= UInt64(outputCapacity) else { return nil }

        let assignmentCount = Int(output[0])
        guard assignmentCount <= definitions.count, 1 + assignmentCount * 2 + 2 == Int(wordCount) else { return nil }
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
