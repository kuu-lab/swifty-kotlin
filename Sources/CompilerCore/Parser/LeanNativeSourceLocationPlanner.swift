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

        // The Lean plan ignores misaligned positions, and an aligned table
        // containing only nil ranges has the same uniform instruction choice:
        // function-position fallback, no stack-trace position, default file.
        // Ask Lean for one representative row and repeat its actual result;
        // retain the original size guard and every nonuniform input.
        let uniformInstructionPlan = bodyCount > 0
            && (instructionRanges.count != bodyCount
                || !instructionRanges.contains(where: { $0 != nil }))
        let plannedBodyCount = uniformInstructionPlan ? 1 : bodyCount
        let plannedRanges = uniformInstructionPlan ? [] : instructionRanges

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
        words.append(UInt64(plannedBodyCount))
        words.append(UInt64(plannedRanges.count))

        if plannedRanges.isEmpty {
            // Without instruction positions, Lean only observes membership of
            // the function's file (and only when a source manager exists).
            if sourceManagerAvailable, let file = functionRange?.start.file,
               debugFileIDs.contains(file)
            {
                words.append(1)
                words.append(UInt64(bitPattern: Int64(file.rawValue)))
            } else {
                words.append(0)
            }
        } else {
            let sortedFileIDs = debugFileIDs.sorted { $0.rawValue < $1.rawValue }
            words.append(UInt64(sortedFileIDs.count))
            words.append(contentsOf: sortedFileIDs.map { UInt64(bitPattern: Int64($0.rawValue)) })
        }
        for range in plannedRanges {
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
            capacityBoost: plannedBodyCount * 4
        ), result.valid != 0,
              result.plan.count == 2 + plannedBodyCount * 4,
              let functionPosition = PositionChoice(rawValue: result.plan[0]),
              let functionFile = FileChoice(rawValue: result.plan[1])
        else {
            preconditionFailure("Lean native source-location planner returned an invalid plan")
        }

        var instructions: [InstructionPlan] = []
        instructions.reserveCapacity(plannedBodyCount)
        for index in 0 ..< plannedBodyCount {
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
            instructions: uniformInstructionPlan
                ? Array(repeating: instructions[0], count: bodyCount)
                : instructions
        )
    }
}
