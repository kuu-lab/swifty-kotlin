package enum LeanNativeSourceLocationPlanner {
    package enum PositionChoice: UInt64 {
        case none = 0
        case function = 1
        case instruction = 2
    }

    package enum FileChoice: UInt64 {
        case defaultFile = 0
        case function = 1
        case instruction = 2
    }

    package struct InstructionPlan {
        package let debugPosition: PositionChoice
        package let localVariablePosition: PositionChoice
        package let runtimeStackTracePosition: PositionChoice
        package let localVariableFile: FileChoice
    }

    package struct Plan {
        package let functionPosition: PositionChoice
        package let functionFile: FileChoice
        package let instructions: [InstructionPlan]
    }

    package static func plan(
        functionRange: SourceRange?,
        instructionRanges: [SourceRange?],
        bodyCount: Int,
        sourceManagerAvailable: Bool,
        debugFileIDs: Set<FileID>
    ) -> Plan {
        guard bodyCount >= 0,
              bodyCount <= Int.max / 4,
              instructionRanges.count <= (Int.max - 7) / 3,
              debugFileIDs.count <= Int.max - 7 - instructionRanges.count * 3
        else {
            preconditionFailure("Native source-location plan input exceeds the supported size")
        }

        var words: [UInt64] = [
            sourceManagerAvailable ? 1 : 0,
            functionRange == nil ? 0 : 1,
        ]
        if let start = functionRange?.start {
            words.append(UInt64(bitPattern: Int64(start.file.rawValue)))
            words.append(UInt64(bitPattern: Int64(start.offset)))
        } else {
            words.append(contentsOf: [0, 0])
        }
        words.append(UInt64(bodyCount))
        words.append(UInt64(instructionRanges.count))

        let sortedFileIDs = debugFileIDs.sorted { $0.rawValue < $1.rawValue }
        words.append(UInt64(sortedFileIDs.count))
        words.append(contentsOf: sortedFileIDs.map { UInt64(bitPattern: Int64($0.rawValue)) })
        for range in instructionRanges {
            if let start = range?.start {
                words.append(1)
                words.append(UInt64(bitPattern: Int64(start.file.rawValue)))
                words.append(UInt64(bitPattern: Int64(start.offset)))
            } else {
                words.append(contentsOf: [0, 0, 0])
            }
        }

        guard let result = LeanParser.runScan(
            NativeSourceLocationPlanScanInput(words: words),
            capacityBoost: bodyCount * 4
        ), result.valid != 0,
              result.plan.count == 2 + bodyCount * 4,
              let functionPosition = PositionChoice(rawValue: result.plan[0]),
              let functionFile = FileChoice(rawValue: result.plan[1])
        else {
            preconditionFailure("Lean native source-location planner returned an invalid plan")
        }

        var instructions: [InstructionPlan] = []
        instructions.reserveCapacity(bodyCount)
        for index in 0 ..< bodyCount {
            let offset = 2 + index * 4
            guard let debugPosition = PositionChoice(rawValue: result.plan[offset]),
                  let localVariablePosition = PositionChoice(rawValue: result.plan[offset + 1]),
                  let runtimeStackTracePosition = PositionChoice(rawValue: result.plan[offset + 2]),
                  let localVariableFile = FileChoice(rawValue: result.plan[offset + 3])
            else {
                preconditionFailure("Lean native source-location planner returned an unknown selector")
            }
            instructions.append(InstructionPlan(
                debugPosition: debugPosition,
                localVariablePosition: localVariablePosition,
                runtimeStackTracePosition: runtimeStackTracePosition,
                localVariableFile: localVariableFile
            ))
        }

        return Plan(
            functionPosition: functionPosition,
            functionFile: functionFile,
            instructions: instructions
        )
    }
}
