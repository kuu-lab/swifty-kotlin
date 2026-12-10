package enum LeanWasmDispatcherPlanner {
    enum BridgeError: Error, CustomStringConvertible {
        case invalidResult

        var description: String { "invalid response from the Lean Wasm dispatcher planner" }
    }

    package static func plan(
        _ body: [KIRInstruction]
    ) throws -> (blocks: [Range<Int>], blockByLabel: [Int32: Int]) {
        var words: [UInt64] = []
        words.reserveCapacity(2 * body.count)
        for instruction in body {
            switch instruction {
            case let .label(label):
                words.append(1)
                words.append(UInt64(UInt32(bitPattern: label)))
            case .jump, .jumpIfEqual, .jumpIfNotNull,
                 .rethrow, .returnUnit, .returnValue, .nonLocalReturn, .resumeNonLocalReturn:
                words.append(2)
                words.append(0)
            default:
                words.append(0)
                words.append(0)
            }
        }

        guard let output = LeanParser.runScan(
            WasmDispatcherBlocksScanInput(words: words),
            capacityBoost: words.count
        )?.output,
              let countWord = output.first,
              let blockCount = Int(exactly: countWord),
              (output.count - 1).isMultiple(of: 2),
              blockCount <= (output.count - 1) / 2
        else { throw BridgeError.invalidResult }

        var blocks: [Range<Int>] = []
        blocks.reserveCapacity(blockCount)
        var previousEnd = 0
        let labelOffset = 1 + 2 * blockCount
        for offset in stride(from: 1, to: labelOffset, by: 2) {
            guard let start = Int(exactly: output[offset]),
                  let end = Int(exactly: output[offset + 1]),
                  start == previousEnd, start < end, end <= body.count
            else { throw BridgeError.invalidResult }
            blocks.append(start..<end)
            previousEnd = end
        }
        guard previousEnd == body.count else { throw BridgeError.invalidResult }

        var blockByLabel: [Int32: Int] = [:]
        blockByLabel.reserveCapacity((output.count - labelOffset) / 2)
        for offset in stride(from: labelOffset, to: output.count, by: 2) {
            guard let label = UInt32(exactly: output[offset]),
                  let blockIndex = Int(exactly: output[offset + 1]),
                  blockIndex < blockCount,
                  blockByLabel.updateValue(blockIndex, forKey: Int32(bitPattern: label)) == nil
            else { throw BridgeError.invalidResult }
        }
        return (blocks, blockByLabel)
    }
}
