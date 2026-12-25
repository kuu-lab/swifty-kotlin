import Foundation

public enum LeanWasmBranchDepth {
    public static func depth(for label: Int32, in activeStack: [Int32]) throws -> Int? {
        try LeanParser.wasmBranchDepth(for: label, in: activeStack)
    }
}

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

package enum LeanWasmFunctionName {
    private typealias WasmFunctionNameQuery = @convention(c) (
        UnsafeRawPointer, UInt8, UInt64
    ) -> UInt64
    private typealias WasmFunctionNameEnd = @convention(c) (
        UnsafeRawPointer, WasmFunctionNameQuery, UInt64
    ) -> UInt64

    private enum WasmFunctionNameQueryKind: UInt8 {
        case namespaceSeparator = 0
        case syntheticIDSuffix = 1
        case numberSuffix = 2
        case syntheticPrefix = 3
    }

    private static let wasmFunctionNameEndEntry = LeanParser.featureSymbol(
        "kswiftk_lean_parser_wasm_function_name", as: WasmFunctionNameEnd.self
    )

    package static func demangle(_ name: String) -> String? {
        let prefix = "kk_fn_"
        guard name.hasPrefix(prefix) else { return nil }
        guard let compute = wasmFunctionNameEndEntry else {
            preconditionFailure("Lean Wasm function name demangler is unavailable")
        }
        let inner = String(name.dropFirst(prefix.count))
        let end = UInt64(inner.utf8.count)
        let result = withUnsafePointer(to: inner) { compute($0, queryWasmFunctionName, end) }
        precondition(result <= end, "Lean returned an invalid Wasm function name boundary")
        return wasmFunctionNamePrefix(inner, endOffset: result)
    }

    private static let queryWasmFunctionName: WasmFunctionNameQuery = { pointer, tag, endOffset in
        let inner = pointer.assumingMemoryBound(to: String.self).pointee
        let name = wasmFunctionNamePrefix(inner, endOffset: endOffset)
        guard let kind = WasmFunctionNameQueryKind(rawValue: tag) else {
            preconditionFailure("Lean requested an unknown Wasm function name query")
        }
        let separator: String
        switch kind {
        case .namespaceSeparator: separator = "__"
        case .syntheticIDSuffix: separator = "_s"
        case .numberSuffix: separator = "_"
        case .syntheticPrefix: return name.hasPrefix("__") ? 0 : .max
        }
        // Foundation matching and Swift numeric graphemes define the suffix boundaries.
        guard let range = name.range(of: separator, options: .backwards) else { return .max }
        if kind != .namespaceSeparator {
            let suffix = name[range.upperBound...]
            guard !suffix.isEmpty, suffix.allSatisfy(\.isNumber) else { return .max }
        }
        return UInt64(name[..<range.lowerBound].utf8.count)
    }

    private static func wasmFunctionNamePrefix(_ name: String, endOffset: UInt64) -> String {
        if endOffset == name.utf8.count { return name }
        return String(decoding: name.utf8.prefix(Int(endOffset)), as: UTF8.self)
    }
}

package enum LeanWasmStaticDataLayout {
    package struct Placement: Equatable {
        package let offset: Int64
        package let nextCursor: Int64
    }

    package struct Heap: Equatable {
        package let base: Int64
        package let pages: Int
    }

    package static func place(cursor: Int64, length: Int) -> Placement? {
        guard let cursor = UInt64(exactly: cursor),
              let length = UInt64(exactly: length),
              let packed = LeanParser.placeWasmStaticData(cursor: cursor, length: length),
              packed != UInt64.max
        else { return nil }
        return Placement(
            offset: Int64(UInt32(truncatingIfNeeded: packed)),
            nextCursor: Int64(packed >> 32)
        )
    }

    package static func finish(cursor: Int64) -> Heap? {
        guard let cursor = UInt64(exactly: cursor),
              let packed = LeanParser.finishWasmStaticData(cursor: cursor),
              packed != UInt64.max
        else { return nil }
        return Heap(base: Int64(UInt32(truncatingIfNeeded: packed)), pages: Int(packed >> 32))
    }
}

public enum LeanLEB128Encoder {
    // Single-byte immediates dominate the generated Wasm stream. Keep the
    // finite domain of successful Lean encodings once, without implementing
    // a second encoder or caching arbitrary input values.
    private static let unsignedSmall: [[UInt8]?] = (0 ... 127).map {
        LeanParser.unsignedLEB128(UInt64($0))
    }
    private static let signedSmall: [[UInt8]?] = (-64 ... 63).map {
        LeanParser.signedLEB128(Int64($0))
    }

    public static func unsigned(_ value: UInt64) -> [UInt8]? {
        if value < 128, let bytes = unsignedSmall[Int(value)] { return bytes }
        return LeanParser.unsignedLEB128(value)
    }

    public static func signed(_ value: Int64) -> [UInt8]? {
        if (-64 ... 63).contains(value), let bytes = signedSmall[Int(value) + 64] { return bytes }
        return LeanParser.signedLEB128(value)
    }
}
