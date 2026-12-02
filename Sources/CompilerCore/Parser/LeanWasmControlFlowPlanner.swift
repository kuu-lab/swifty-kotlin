package enum LeanWasmControlFlowPlanner {
    package struct Interval: Hashable {
        package let label: Int32
        package let open: Int
        package let close: Int
        package let isLoop: Bool

        package init(label: Int32, open: Int, close: Int, isLoop: Bool) {
            self.label = label
            self.open = open
            self.close = close
            self.isLoop = isLoop
        }
    }

    enum BridgeError: Error, CustomStringConvertible {
        case invalidResult

        var description: String { "invalid response from the Lean Wasm control-flow planner" }
    }

    package static func plan(_ body: [KIRInstruction]) throws -> [Interval]? {
        var labelPositions: [Int32: Int] = [:]
        var edges: [UInt64] = []
        for (position, instruction) in body.enumerated() {
            switch instruction {
            case let .label(label):
                if labelPositions[label] == nil { labelPositions[label] = position }
            case let .jump(target), let .jumpIfEqual(_, _, target), let .jumpIfNotNull(_, target):
                edges.append(UInt64(UInt32(bitPattern: target)))
                edges.append(UInt64(position))
            default:
                break
            }
        }
        guard !labelPositions.isEmpty, !edges.isEmpty else { return [] }
        var input: [UInt64] = [UInt64(labelPositions.count)]
        input.reserveCapacity(1 + 2 * labelPositions.count + edges.count)
        for (label, position) in labelPositions {
            input.append(UInt64(UInt32(bitPattern: label)))
            input.append(UInt64(position))
        }
        input.append(contentsOf: edges)

        guard let output = LeanParser.wasmControlFlowIntervals(input, outputCapacity: 1 + 4 * labelPositions.count),
              let status = output.first
        else { throw BridgeError.invalidResult }
        if status == 0, output.count == 1 { return nil }
        guard status == 1, (output.count - 1).isMultiple(of: 4) else { throw BridgeError.invalidResult }

        var intervals: [Interval] = []
        intervals.reserveCapacity((output.count - 1) / 4)
        for offset in stride(from: 1, to: output.count, by: 4) {
            guard let label = UInt32(exactly: output[offset]),
                  let open = Int(exactly: output[offset + 1]),
                  let close = Int(exactly: output[offset + 2]),
                  open < close, close <= body.count,
                  output[offset + 3] <= 1
            else { throw BridgeError.invalidResult }
            intervals.append(Interval(label: Int32(bitPattern: label), open: open, close: close, isLoop: output[offset + 3] == 1))
        }
        return intervals
    }
}
