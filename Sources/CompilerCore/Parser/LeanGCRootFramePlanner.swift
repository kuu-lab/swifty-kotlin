public enum LeanGCRootFramePlanner {
    package enum InstructionKind: UInt32, Sendable {
        case nop = 0
        case beginBlock = 1
        case endBlock = 2
        case label = 3
        case jump = 4
        case jumpIfEqual = 5
        case constValue = 6
        case binary = 7
        case unary = 8
        case nullAssert = 9
        case call = 10
        case virtualCall = 11
        case jumpIfNotNull = 12
        case copy = 13
        case storeGlobal = 14
        case loadGlobal = 15
        case rethrow = 16
        case returnIfEqual = 17
        case returnUnit = 18
        case returnValue = 19
        case nonLocalReturn = 20
        case beginNonLocalReturnScope = 21
        case endNonLocalReturnScope = 22
        case resumeNonLocalReturn = 23
        case beginFinallyCleanup = 24
        case endFinallyCleanup = 25
        case beginFinallyGuard = 26
        case endFinallyGuard = 27
    }

    public struct Plan: Equatable, Sendable {
        public let expressionIDs: [Int32]
        public let parameterSlots: [Int]
        public let expressionSlots: [Int]
    }

    package static func appendInstruction(
        _ kind: InstructionKind,
        expressionIDs: [Int32],
        rootEligible: [Bool],
        to words: inout [UInt64]
    ) -> Bool {
        guard expressionIDs.count == rootEligible.count,
              !expressionIDs.isEmpty,
              expressionIDs.count <= Int(UInt32.max)
        else { return false }
        if words.isEmpty { words.append(0) }
        guard words[0] < UInt64.max else { return false }
        words[0] += 1
        words.append((UInt64(kind.rawValue) << 32) | UInt64(expressionIDs.count))
        for (expressionID, isRootEligible) in zip(expressionIDs, rootEligible) {
            var field = UInt64(UInt32(bitPattern: expressionID))
            if isRootEligible { field |= 0x8000000000000000 }
            words.append(field)
        }
        return true
    }

    public static func plan(
        parameterIndices: [Int],
        instructionWords: [UInt64]
    ) -> Plan? {
        guard parameterIndices.allSatisfy({ $0 >= 0 && UInt64($0) <= UInt64(UInt32.max) }),
              parameterIndices.count <= Int.max - instructionWords.count - 2
        else { return nil }
        var input: [UInt64] = [UInt64(parameterIndices.count)]
        input.append(contentsOf: parameterIndices.map(UInt64.init))
        input.append(instructionWords.first ?? 0)
        input.append(contentsOf: instructionWords.dropFirst())
        guard let result = LeanParser.runScan(
            GCRootFramePlanScanInput(values: input),
            capacityBoost: instructionWords.count
        ), result.valid != 0, !result.output.isEmpty,
              let expressionCount = Int(exactly: result.output[0]),
              expressionCount <= Int.max - parameterIndices.count - 1
        else { return nil }

        let slotsOffset = 1 + expressionCount
        let (expectedCount, overflow) = slotsOffset.addingReportingOverflow(parameterIndices.count + expressionCount)
        guard !overflow, result.output.count == expectedCount else { return nil }
        let expressionIDs = result.output[1 ..< slotsOffset].map { Int32(bitPattern: UInt32(truncatingIfNeeded: $0)) }
        guard zip(expressionIDs, expressionIDs.dropFirst()).allSatisfy({ pair in pair.0 < pair.1 }) else { return nil }
        let parameterSlots = result.output[slotsOffset ..< slotsOffset + parameterIndices.count]
            .compactMap { Int(exactly: $0) }
        let expressionSlots = result.output[slotsOffset + parameterIndices.count ..< expectedCount]
            .compactMap { Int(exactly: $0) }
        guard parameterSlots.count == parameterIndices.count,
              expressionSlots.count == expressionCount,
              parameterSlots.enumerated().allSatisfy({ $0.element == $0.offset }),
              expressionSlots.enumerated().allSatisfy({ $0.element == parameterIndices.count + $0.offset })
        else { return nil }
        return Plan(expressionIDs: expressionIDs, parameterSlots: parameterSlots, expressionSlots: expressionSlots)
    }

    public static func slots(
        parameterIndices: [Int],
        expressionIDs: [Int32]
    ) -> (parameterSlots: [Int], expressionSlots: [Int])? {
        LeanParser.gcRootFrameSlots(parameterIndices: parameterIndices, expressionIDs: expressionIDs)
    }
}
