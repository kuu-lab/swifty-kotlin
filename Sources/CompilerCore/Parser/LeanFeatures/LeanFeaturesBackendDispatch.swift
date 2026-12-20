import Foundation
import RuntimeABI

// MARK: - BackendCodegenSupport

extension LeanParser {
    static func jvmBranchPatch(codeSize: UInt64, opcodePC: UInt64, targetPC: UInt64, wide: Bool) -> UInt64? {
        runWordBatch([JVMBranchPatchInput(
            codeSize: codeSize, opcodePC: opcodePC, targetPC: targetPC, wide: wide ? 1 : 0
        )])?.first?.operand
    }
}

extension LeanParser {
    enum JVMClassCursorWidth: UInt8 {
        case skip = 0
        case u1 = 1
        case u2 = 2
        case u4 = 4
    }

    private typealias JVMClassCursorScan = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<Int>, UInt8, UInt64
    ) -> UInt64

    private static let jvmClassCursorScan = featureSymbol(
        "kswiftk_lean_parser_scan_jvm_class_cursor", as: JVMClassCursorScan.self
    )

    static func scanJVMClassCursor(
        _ bytes: [UInt8], position: inout Int, width: JVMClassCursorWidth, distance: Int = 0
    ) -> UInt32? {
        guard position >= 0 else { return nil }
        let scan = requireLeanResult(jvmClassCursorScan)
        let word = bytes.withUnsafeBufferPointer { buffer in
            scan(buffer.baseAddress, buffer.count, &position, width.rawValue, UInt64(bitPattern: Int64(distance)))
        }
        let invalidCursor = UInt64(UInt32.max) + 1
        precondition(word <= invalidCursor, "The bundled Lean library failed to scan the JVM class cursor.")
        return UInt32(exactly: word)
    }
}


package struct JVMConstantPoolSeedEntryPlan: Equatable {
    package let bytes: [UInt8]
    package let indexed: Bool
}

extension LeanJVMConstantPool {
    package static func seedPlan(entries: [[UInt8]]) -> (valid: Bool, entries: [JVMConstantPoolSeedEntryPlan])? {
        var input: [UInt8] = []
        appendUInt64LE(UInt64(entries.count), to: &input)
        for entry in entries {
            appendUInt64LE(UInt64(entry.count), to: &input)
            input.append(contentsOf: entry)
        }

        guard let result = LeanParser.runScan(
            JVMConstantPoolSeedingInput(bytes: input),
            capacityBoost: entries.count + 16
        ), let byteCountWord = result.words.first, byteCountWord <= UInt64(Int.max) else {
            return nil
        }

        let byteCount = Int(byteCountWord)
        guard byteCount >= 8, result.words.count == 1 + (byteCount + 7) / 8 else { return nil }
        var payload: [UInt8] = []
        payload.reserveCapacity(byteCount)
        for index in 0..<byteCount {
            let word = result.words[1 + index / 8]
            payload.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }

        var offset = 0
        guard let valid = readUInt64LE(payload, at: &offset) else { return nil }
        if valid == 0 {
            return offset == payload.count ? (false, []) : nil
        }
        guard valid == 1, let count = readUInt64LE(payload, at: &offset), count <= Int.max else { return nil }
        var plans: [JVMConstantPoolSeedEntryPlan] = []
        plans.reserveCapacity(Int(count))
        for _ in 0..<Int(count) {
            guard let length = readUInt64LE(payload, at: &offset), length <= Int.max,
                  let indexed = readUInt64LE(payload, at: &offset), indexed <= 1,
                  length <= payload.count - offset
            else { return nil }
            let bytes = Array(payload[offset..<offset + Int(length)])
            offset += Int(length)
            plans.append(JVMConstantPoolSeedEntryPlan(bytes: bytes, indexed: indexed == 1))
        }
        guard offset == payload.count else { return nil }
        return (true, plans)
    }

    private static func appendUInt64LE(_ value: UInt64, to bytes: inout [UInt8]) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func readUInt64LE(_ bytes: [UInt8], at offset: inout Int) -> UInt64? {
        guard bytes.count - offset >= 8 else { return nil }
        var value: UInt64 = 0
        for index in 0..<8 {
            value |= UInt64(bytes[offset + index]) << UInt64(index * 8)
        }
        offset += 8
        return value
    }
}


extension LeanParser {
    private static let roundTripJVMMethodInputEntry = featureSymbol("kswiftk_lean_parser_jvm_method_input", as: RoundTripJVMMethodInput.self)

    private typealias RoundTripJVMMethodInput = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int) -> Int

    static func roundTripJVMMethodInput(_ input: [UInt64], outputCount: Int) -> [UInt64]? {
        guard let roundTripJVMMethodInputCall = roundTripJVMMethodInputEntry, !input.isEmpty, outputCount > 0 else { return nil }
        var output = Array(repeating: UInt64.max, count: outputCount)
        let count = input.withUnsafeBufferPointer { words in
            output.withUnsafeMutableBufferPointer { result in
                roundTripJVMMethodInputCall(words.baseAddress!, words.count, result.baseAddress!, result.count)
            }
        }
        return count == outputCount ? output : nil
    }
}


extension LeanParser {
    static func jvmNameHashSuffix(utf8Bytes: [UInt8]) -> String? {
        var input: [UInt64] = [UInt64(utf8Bytes.count)]
        input.reserveCapacity(1 + utf8Bytes.count)
        input.append(contentsOf: utf8Bytes.map(UInt64.init))
        guard let result = runScan(
            JVMNameHashInput(words: input),
            capacityBoost: 16
        ), result.valid != 0, result.bytes.count == 7 else { return nil }
        let bytes = result.bytes.map { UInt8(truncatingIfNeeded: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

extension LeanParser {
    struct JVMRawMethodLayout {
        struct Attribute {
            let nameIndex: Int
            let payload: Range<Int>
        }

        let access: UInt16
        let nameIndex: Int
        let descriptorIndex: Int
        let attributes: [Attribute]
        let code: Range<Int>?
        let end: Int
    }

    struct JVMRawCodeLayout {
        let maxStack: UInt16
        let maxLocals: UInt16
        let code: Range<Int>
        let exceptions: [(start: UInt16, end: UInt16, handler: UInt16, type: UInt16)]
        let stackMap: Range<Int>?
    }

    private typealias MatchName = @convention(c) (UnsafeMutableRawPointer, UInt16) -> UInt8
    private typealias EmitRow = @convention(c) (UnsafeMutableRawPointer, Int, Int, Int, Int) -> Void
    private typealias RawScanner = @convention(c) (
        UnsafePointer<UInt8>?, Int, Int, UnsafeMutableRawPointer, MatchName, EmitRow, UnsafeMutablePointer<Int>
    ) -> UInt64

    private struct RawScanCallbacks {
        let matchesName: (Int) -> Bool
        let emitRow: (Int, Int, Int, Int) -> Void
    }

    private static let rawMethodScanner = featureSymbol("kswiftk_lean_parser_scan_jvm_raw_method", as: RawScanner.self)
    private static let rawCodeScanner = featureSymbol("kswiftk_lean_parser_scan_jvm_raw_code", as: RawScanner.self)

    static func scanJVMRawMethod(
        _ bytes: [UInt8], at start: Int, codeNameIndices: Set<Int>
    ) -> JVMRawMethodLayout? {
        var attributes: [JVMRawMethodLayout.Attribute] = []
        guard let words = scanJVMRawLayout(
            rawMethodScanner, bytes, start: start, end: bytes.count, matchesName: codeNameIndices.contains,
            emitRow: { name, lower, upper, _ in
                attributes.append(.init(nameIndex: name, payload: lower..<upper))
            }
        ) else { return nil }
        return JVMRawMethodLayout(
            access: UInt16(words[0]), nameIndex: words[1], descriptorIndex: words[2], attributes: attributes,
            code: words[4] == 0 ? nil : words[4]..<words[5], end: words[3]
        )
    }

    static func scanJVMRawCode(
        _ bytes: [UInt8], at start: Int, size: Int, pool: JVMRawConstantPool
    ) -> JVMRawCodeLayout? {
        guard start >= 0, start <= bytes.count, size >= 0, size <= bytes.count - start else { return nil }
        var exceptions: [(start: UInt16, end: UInt16, handler: UInt16, type: UInt16)] = []
        guard let words = scanJVMRawLayout(
            rawCodeScanner, bytes, start: start, end: start + size,
            matchesName: { pool.utf8($0) == "StackMapTable" },
            emitRow: { lower, upper, handler, type in
                exceptions.append((UInt16(lower), UInt16(upper), UInt16(handler), UInt16(type)))
            }
        ) else { return nil }
        return JVMRawCodeLayout(
            maxStack: UInt16(words[0]), maxLocals: UInt16(words[1]), code: words[2]..<words[3],
            exceptions: exceptions, stackMap: words[4] == 0 ? nil : words[4]..<words[5]
        )
    }

    private static func scanJVMRawLayout(
        _ scanner: RawScanner?,
        _ bytes: [UInt8],
        start: Int,
        end: Int,
        matchesName: @escaping (Int) -> Bool,
        emitRow: @escaping (Int, Int, Int, Int) -> Void
    ) -> [Int]? {
        guard start >= 0, start <= end else { return nil }
        let scan = requireLeanResult(scanner)
        var callbacks = RawScanCallbacks(matchesName: matchesName, emitRow: emitRow)
        var words = [Int](repeating: 0, count: 6)
        let status = bytes.withUnsafeBufferPointer { input in
            words.withUnsafeMutableBufferPointer { output in
                withUnsafeMutablePointer(to: &callbacks) { state in
                    scan(
                        input.baseAddress, start, end, state,
                        { state, name in
                            state.assumingMemoryBound(to: RawScanCallbacks.self).pointee.matchesName(Int(name)) ? 1 : 0
                        },
                        { state, a, b, c, d in
                            state.assumingMemoryBound(to: RawScanCallbacks.self).pointee.emitRow(a, b, c, d)
                        },
                        output.baseAddress!
                    )
                }
            }
        }
        precondition(status <= 1, "The bundled Lean library failed to scan a JVM method layout.")
        return status == 1 ? words : nil
    }
}


enum JVMSequenceAggregateProjection: UInt64 {
    case unavailable = 0
    case typed = 1
    case star = 2
}

enum JVMSequenceAggregateElementKind: UInt64 {
    case unsupported = 0
    case byte = 1
    case short = 2
    case int = 3
    case long = 4
    case float = 5
    case double = 6
    case ubyte = 7
    case ushort = 8
    case uint = 9
    case ulong = 10
    case char = 11
    case boolean = 12

    init(_ primitive: PrimitiveType) {
        switch primitive {
        case .byte: self = .byte
        case .short: self = .short
        case .int: self = .int
        case .long: self = .long
        case .float: self = .float
        case .double: self = .double
        case .ubyte: self = .ubyte
        case .ushort: self = .ushort
        case .uint: self = .uint
        case .ulong: self = .ulong
        case .char: self = .char
        case .boolean: self = .boolean
        }
    }

    init(_ jvmType: JVMValueType) {
        switch jvmType {
        case .byte: self = .byte
        case .short: self = .short
        case .int: self = .int
        case .long: self = .long
        case .float: self = .float
        case .double: self = .double
        case .ubyte: self = .ubyte
        case .ushort: self = .ushort
        case .uint: self = .uint
        case .ulong: self = .ulong
        case .char: self = .char
        case .boolean: self = .boolean
        case .unsignedArray, .string, .unit, .reference: self = .unsupported
        }
    }
}

enum JVMSequenceAggregateNumericType: UInt64 {
    case int = 1
    case long = 2
    case float = 3
    case double = 4
    case uint = 5
    case ulong = 6

    var jvmValueType: JVMValueType {
        switch self {
        case .int: .int
        case .long: .long
        case .float: .float
        case .double: .double
        case .uint: .uint
        case .ulong: .ulong
        }
    }

    func semaType(in types: TypeSystem) -> TypeID {
        switch self {
        case .int: types.intType
        case .long: types.longType
        case .float: types.floatType
        case .double: types.doubleType
        case .uint: types.uintType
        case .ulong: types.ulongType
        }
    }
}

struct JVMSequenceAggregatePlan {
    let resultType: JVMSequenceAggregateNumericType
    let accumulatorType: JVMSequenceAggregateNumericType
    let usesCounter: Bool
    let emptyAverageIsNaN: Bool
}

enum LeanJVMSequenceAggregatePlanner {
    static func plan(
        member: String,
        projection: JVMSequenceAggregateProjection,
        element: JVMSequenceAggregateElementKind
    ) -> JVMSequenceAggregatePlan? {
        let operation: UInt64 = switch member {
        case "sum": 1
        case "average": 2
        default: 0
        }
        guard let result = LeanParser.runScan(JVMSequenceAggregatePlanInput(
            operation: operation,
            projection: projection.rawValue,
            elementType: element.rawValue
        )), result.output.count == 5, result.output[0] == 1,
           let resultType = JVMSequenceAggregateNumericType(rawValue: result.output[1]),
           let accumulatorType = JVMSequenceAggregateNumericType(rawValue: result.output[2]),
           result.output[3] <= 1, result.output[4] <= 1
        else {
            return nil
        }
        return JVMSequenceAggregatePlan(
            resultType: resultType,
            accumulatorType: accumulatorType,
            usesCounter: result.output[3] != 0,
            emptyAverageIsNaN: result.output[4] != 0
        )
    }
}


struct JVMStaticMemberBridgeCandidate: Equatable {
    let hasSymbol: Bool
    let modifierBits: UInt64
    let isSuspend: Bool
    let resultIsUnit: Bool
    let annotations: [String]
}

struct JVMStaticMemberBridgePolicy: Equatable {
    let generatesBridge: Bool
    let access: UInt16
    let isSuspend: Bool
    let resultIsUnit: Bool
    let isJvmSynthetic: Bool
    let isSynthetic: Bool
    let isMetadataHidden: Bool
    let checksParameters: Bool
}

extension LeanParser {
    private static func appendJVMStaticMemberU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendJVMStaticMemberString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendJVMStaticMemberU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    private static func appendJVMStaticMemberBool(_ bytes: inout [UInt8], _ value: Bool) {
        appendJVMStaticMemberU64(&bytes, value ? 1 : 0)
    }

    /// Plans companion `@JvmStatic` bridges in candidate order. Each output row
    /// is `[generate, access, suspend, unit, user-synthetic, compiler-synthetic,
    /// metadata-hidden, checks-parameters]`.
    static func jvmStaticMemberBridgePolicies(
        ownerIsInterface: Bool,
        candidates: [JVMStaticMemberBridgeCandidate]
    ) -> [JVMStaticMemberBridgePolicy]? {
        var input: [UInt8] = []
        appendJVMStaticMemberU64(&input, UInt64(candidates.count))
        appendJVMStaticMemberBool(&input, ownerIsInterface)
        for candidate in candidates {
            appendJVMStaticMemberBool(&input, candidate.hasSymbol)
            appendJVMStaticMemberU64(&input, candidate.modifierBits)
            appendJVMStaticMemberBool(&input, candidate.isSuspend)
            appendJVMStaticMemberBool(&input, candidate.resultIsUnit)
            appendJVMStaticMemberU64(&input, UInt64(candidate.annotations.count))
            for annotation in candidate.annotations {
                appendJVMStaticMemberString(&input, annotation)
            }
        }

        guard let result = runScan(JVMStaticMembersInput(bytes: input), capacityBoost: candidates.count * 8 + 1),
              let count = result.words.first,
              count == UInt64(candidates.count),
              result.words.count == 1 + candidates.count * 8
        else { return nil }

        func boolean(_ word: UInt64) -> Bool? {
            return switch word {
            case 0: false
            case 1: true
            default: nil
            }
        }

        var policies: [JVMStaticMemberBridgePolicy] = []
        policies.reserveCapacity(candidates.count)
        for (index, candidate) in candidates.enumerated() {
            let offset = 1 + index * 8
            let row = Array(result.words[offset ..< offset + 8])
            guard let generatesBridge = boolean(row[0]),
                  let isSuspend = boolean(row[2]),
                  let resultIsUnit = boolean(row[3]),
                  let isJvmSynthetic = boolean(row[4]),
                  let isSynthetic = boolean(row[5]),
                  let isMetadataHidden = boolean(row[6]),
                  let checksParameters = boolean(row[7]),
                  row[1] <= UInt64(UInt16.max),
                  isSuspend == candidate.isSuspend,
                  resultIsUnit == candidate.resultIsUnit,
                  !isSynthetic,
                  isMetadataHidden,
                  !checksParameters,
                  (!isJvmSynthetic || row[1] & 0x1000 != 0)
            else { return nil }
            policies.append(JVMStaticMemberBridgePolicy(
                generatesBridge: generatesBridge,
                access: UInt16(row[1]),
                isSuspend: isSuspend,
                resultIsUnit: resultIsUnit,
                isJvmSynthetic: isJvmSynthetic,
                isSynthetic: isSynthetic,
                isMetadataHidden: isMetadataHidden,
                checksParameters: checksParameters
            ))
        }
        return policies
    }
}


package enum LeanWasmBoxUnboxFamily: UInt64 {
    case none = 0
    case box = 1
    case unbox = 2
}

package struct LeanWasmBoxUnboxClassification: Equatable {
    package let family: LeanWasmBoxUnboxFamily
    package let helper: String?
}

extension LeanParser {
    private static let wasmBoxUnboxEntry = featureSymbol(
        "kswiftk_lean_parser_wasm_box_unbox_classify", as: WordPlan.self
    )

    /// Runs the Lean Wasm box/unbox family classifier and helper selector.
    /// The wire format is documented in `WasmBoxUnboxFFI.lean`.
    static func wasmBoxUnboxClassification(_ name: String) -> LeanWasmBoxUnboxClassification? {
        guard let entry = wasmBoxUnboxEntry else { return nil }

        let bytes = Array(name.utf8)
        var input = [UInt64(bytes.count)]
        input.append(contentsOf: bytes.map(UInt64.init))

        let maximumHelperByteCount = 64
        let outputCapacity = 2 + maximumHelperByteCount
        var output = Array(repeating: UInt64.max, count: outputCapacity)
        let wordCount = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard wordCount != UInt64.max, wordCount >= 2, Int(wordCount) <= outputCapacity,
              let family = LeanWasmBoxUnboxFamily(rawValue: output[0])
        else { return nil }

        let helperByteCount = Int(output[1])
        guard helperByteCount <= maximumHelperByteCount, 2 + helperByteCount == Int(wordCount),
              output[2 ..< (2 + helperByteCount)].allSatisfy({ $0 <= 255 })
        else { return nil }
        let helperBytes = output[2 ..< (2 + helperByteCount)].map { UInt8($0) }
        return LeanWasmBoxUnboxClassification(
            family: family,
            helper: helperBytes.isEmpty ? nil : String(decoding: helperBytes, as: UTF8.self)
        )
    }
}

package func classifyWasmBoxUnboxNameWithLean(_ name: String) -> LeanWasmBoxUnboxClassification? {
    LeanParser.wasmBoxUnboxClassification(name)
}

extension LeanParser {
    private typealias WasmSectionEncoder = @convention(c) (
        UInt8, UnsafePointer<UInt64>?, Int, UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>?, Int
    ) -> Int

    private static let wasmSectionEncoder = featureSymbol(
        "kswiftk_lean_parser_wasm_code_data_sections", as: WasmSectionEncoder.self
    )

    fileprivate static func wasmCodeDataSection(
        _ section: UInt8, words: [UInt64], payload: [UInt8], framingCapacity: Int
    ) -> [UInt8]? {
        guard let encode = wasmSectionEncoder else { return nil }
        var output = [UInt8](repeating: 0, count: payload.count + framingCapacity)
        let written = words.withUnsafeBufferPointer { words in
            payload.withUnsafeBufferPointer { payload in
                output.withUnsafeMutableBufferPointer { output in
                    encode(
                        section, words.baseAddress, words.count, payload.baseAddress, payload.count,
                        output.baseAddress, output.count
                    )
                }
            }
        }
        guard written >= 0, written <= output.count else { return nil }
        output.removeLast(output.count - written)
        return output
    }
}

package func encodeWasmCodeSectionWithLean(_ bodies: [[UInt8]?]) -> [UInt8]? {
    let lengths: [UInt64] = bodies.map { body in
        body.map { UInt64($0.count) } ?? UInt64.max
    }
    let payload = bodies.lazy.compactMap { $0 }.flatMap { $0 }
    // Each ULEB128 uses at most ten bytes. Missing bodies also need two default bytes.
    return LeanParser.wasmCodeDataSection(
        10, words: lengths, payload: Array(payload), framingCapacity: 10 + 12 * bodies.count
    )
}

package func encodeWasmDataSectionWithLean(_ segments: [(offset: Int64, bytes: [UInt8])]) -> [UInt8]? {
    var words: [UInt64] = []
    words.reserveCapacity(2 * segments.count)
    for segment in segments {
        words.append(UInt64(bitPattern: segment.offset))
        words.append(UInt64(segment.bytes.count))
    }
    let payload = segments.flatMap(\.bytes)
    // Three bytes for the segment flag and opcodes, plus up to ten for each LEB128.
    return LeanParser.wasmCodeDataSection(
        11, words: words, payload: payload, framingCapacity: 10 + 23 * segments.count
    )
}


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


package struct LeanWasmMemberThunk {
    package let helper: String
    package let arity: Int
}

extension LeanParser {
    private static let wasmMemberThunkEntry = featureSymbol(
        "kswiftk_lean_parser_wasm_member_thunk", as: WordPlan.self
    )

    fileprivate static func wasmMemberThunk(
        fqName: [String], parameterCount: Int?
    ) -> LeanWasmMemberThunk?? {
        guard let entry = wasmMemberThunkEntry else { return nil }

        var input = [parameterCount.map { UInt64($0) + 1 } ?? 0]
        for component in fqName {
            // Swift's String equality uses canonical equivalence even for ASCII table keys.
            let bytes = component.precomposedStringWithCanonicalMapping.utf8
            input.append(UInt64(bytes.count))
            input.append(contentsOf: bytes.map(UInt64.init))
        }

        var output = [UInt64](repeating: 0, count: 64)
        let wordCount = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        if wordCount == 0 { return .some(nil) }
        guard wordCount >= 2, wordCount <= UInt64(output.count),
              let arity = Int(exactly: output[0]), arity > 0
        else { return nil }
        let bytes = output[1..<Int(wordCount)].compactMap(UInt8.init(exactly:))
        guard bytes.count == Int(wordCount) - 1, let helper = String(bytes: bytes, encoding: .utf8) else { return nil }
        return .some(LeanWasmMemberThunk(helper: helper, arity: arity))
    }
}

package func resolveWasmMemberThunkWithLean(fqName: [String], parameterCount: Int?) -> LeanWasmMemberThunk? {
    requireLeanResult(LeanParser.wasmMemberThunk(fqName: fqName, parameterCount: parameterCount))
}

extension LeanParser {
    private static let wasmModuleSectionsEntry = featureSymbol(
        "kswiftk_lean_parser_wasm_module_sections", as: WordPlan.self
    )

    static func wasmModuleSections(
        exports: [(name: String, kind: UInt8, index: Int)],
        memoryName: String?,
        tableFunctions: [Int]
    ) -> (exports: [UInt8], elements: [UInt8]?)? {
        guard let encode = wasmModuleSectionsEntry else { return nil }

        var input: [UInt64] = [
            UInt64(exports.count),
            memoryName.map { UInt64($0.utf8.count) } ?? UInt64.max,
            UInt64(tableFunctions.count),
        ]
        let maxULEBSize = 10
        var outputCapacity = 1 + maxULEBSize
        for export in exports {
            let name = export.name.utf8
            input.append(UInt64(name.count))
            input.append(contentsOf: name.lazy.map(UInt64.init))
            input.append(UInt64(export.kind))
            input.append(UInt64(export.index))
            outputCapacity += name.count + 2 * maxULEBSize + 1
        }
        if let name = memoryName?.utf8 {
            input.append(contentsOf: name.lazy.map(UInt64.init))
            outputCapacity += name.count + maxULEBSize + 2
        }
        if !tableFunctions.isEmpty {
            input.append(contentsOf: tableFunctions.lazy.map(UInt64.init))
            outputCapacity += 5 + maxULEBSize * (1 + tableFunctions.count)
        }

        var output = [UInt64](repeating: 0, count: outputCapacity)
        let written = input.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { output in
                encode(input.baseAddress!, input.count, output.baseAddress!, output.count)
            }
        }
        guard written >= 2, written <= UInt64(output.count), output[0] > 0, output[0] < written else {
            return nil
        }
        let elementStart = 1 + Int(output[0])
        let end = Int(written)
        return (
            output[1..<elementStart].map(UInt8.init),
            elementStart == end ? nil : output[elementStart..<end].map(UInt8.init)
        )
    }
}

package func encodeWasmModuleSectionsWithLean(
    exports: [(name: String, kind: UInt8, index: Int)],
    memoryName: String?,
    tableFunctions: [Int]
) -> (exports: [UInt8], elements: [UInt8]?)? {
    LeanParser.wasmModuleSections(exports: exports, memoryName: memoryName, tableFunctions: tableFunctions)
}

extension LeanParser {
    private static let wasmStorageSectionsEntry = featureSymbol(
        "kswiftk_lean_batch_wasm_storage_sections", as: LeanBatchCall.EntryPoint.self
    )

    static func wasmStorageSections(
        tableFunctionCount: Int, memoryMinPages: UInt64, globals: [(mutable: Bool, initValue: Int64)]
    ) -> [UInt8]? {
        var input = [UInt64(tableFunctionCount), memoryMinPages]
        input.reserveCapacity(2 + 2 * globals.count)
        for global in globals {
            input.append(global.mutable ? 1 : 0)
            input.append(UInt64(bitPattern: global.initValue))
        }

        // At most 68 bytes for three section headers, both limits and the global count.
        // Each global adds four fixed bytes and at most ten signed LEB128 bytes.
        let capacity = 68 + 14 * globals.count
        let result = LeanBatchCall.invoke(wasmStorageSectionsEntry, input: input, outputCapacity: capacity)
        guard case let .success(bytes) = result else { return nil }
        return bytes.map(UInt8.init)
    }
}

package func encodeWasmStorageSectionsWithLean(
    tableFunctionCount: Int, memoryMinPages: UInt64, globals: [(mutable: Bool, initValue: Int64)]
) -> [UInt8]? {
    LeanParser.wasmStorageSections(
        tableFunctionCount: tableFunctionCount, memoryMinPages: memoryMinPages, globals: globals
    )
}


package struct LeanWasmTableRegistration {
    package let slot: Int
    package let tableFunctions: [Int]
}

extension LeanParser {
    static func wasmTableSlot(tableFunctions: [Int], functionIndex: Int) -> LeanWasmTableRegistration? {
        guard tableFunctions.allSatisfy({ $0 >= 0 }), functionIndex >= 0
        else { return nil }

        var input = [UInt64(tableFunctions.count)]
        input.append(contentsOf: tableFunctions.map(UInt64.init))
        input.append(UInt64(functionIndex))

        let outputCapacity = tableFunctions.count + 3
        guard let result = runScan(
            WasmTableSlotsInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0 else { return nil }

        let slot = Int(result.slot)
        let newCount = Int(result.tableCount)
        guard result.table.count == newCount,
              newCount == tableFunctions.count || newCount == tableFunctions.count + 1,
              slot >= 0, slot < max(newCount, 1)
        else { return nil }
        let newTable = result.table.map { Int($0) }
        guard newTable.allSatisfy({ $0 >= 0 }) else { return nil }
        return LeanWasmTableRegistration(slot: slot, tableFunctions: newTable)
    }
}

package func registerWasmTableSlotWithLean(
    tableFunctions: [Int],
    functionIndex: Int
) -> LeanWasmTableRegistration? {
    LeanParser.wasmTableSlot(tableFunctions: tableFunctions, functionIndex: functionIndex)
}

package enum LeanWasmSectionEncoder {
    package static func functionNames(_ names: [String]) -> [UInt8]? {
        var words = [UInt64(names.count)]
        for name in names {
            appendBlob(name.utf8, to: &words)
        }
        // Each length can grow by nine bytes and each new index takes up to ten.
        // Reserve room for the custom name, subsection header and vector count.
        return encode(section: 0, words: words, capacityBoost: 26 + 19 * names.count)
    }

    package static func types(_ types: [(params: [UInt8], results: [UInt8])]) -> [UInt8]? {
        var words = [UInt64(types.count)]
        for type in types {
            appendBlob(type.params, to: &words)
            appendBlob(type.results, to: &words)
        }
        return encode(section: 1, words: words, capacityBoost: 19 * types.count)
    }

    package static func imports(
        _ imports: [(module: String, name: String, typeIndex: Int)]
    ) -> [UInt8]? {
        var words = [UInt64(imports.count)]
        for entry in imports {
            appendBlob(entry.module.utf8, to: &words)
            appendBlob(entry.name.utf8, to: &words)
            words.append(UInt64(entry.typeIndex))
        }
        return encode(section: 2, words: words, capacityBoost: 28 * imports.count)
    }

    package static func functions(_ indices: [Int]) -> [UInt8]? {
        encode(section: 3, words: indices.map(UInt64.init), capacityBoost: 9 * indices.count)
    }

    private static func appendBlob(_ bytes: some Collection<UInt8>, to words: inout [UInt64]) {
        words.append(UInt64(bytes.count))
        words.append(contentsOf: bytes.lazy.map(UInt64.init))
    }

    private static func encode(section: UInt8, words: [UInt64], capacityBoost: Int) -> [UInt8]? {
        // Each length or index word may expand to ten ULEB bytes, and each type or import adds one tag.
        let input = WasmTypeImportFunctionScanInput(words: words, sectionID: section)
        guard let result = LeanParser.runScan(input, capacityBoost: capacityBoost), result.valid == 1 else {
            return nil
        }
        return result.bytes.map(UInt8.init)
    }
}

// MARK: - ReflectionMetadataSerialization

package func serializeReflectionMetadataWithLean(records: [MetadataRecord]) -> Data? {
    LeanParser.reflectionMetadataSerialization(records: records)
}

extension LeanParser {
    /// Encodes reflection records as a transport byte stream and decodes the
    /// packed byte blob returned by the generated Lean word binding. All
    /// serialization decisions (simple-name selection, interning, saturation,
    /// offsets, and output bytes) are made by Lean.
    static func reflectionMetadataSerialization(records: [MetadataRecord]) -> Data? {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(records.count * 40)

        func appendLE32(_ value: UInt32) {
            bytes.append(UInt8(value & 0xff))
            bytes.append(UInt8((value >> 8) & 0xff))
            bytes.append(UInt8((value >> 16) & 0xff))
            bytes.append(UInt8((value >> 24) & 0xff))
        }
        func appendLE64(_ value: UInt64) {
            for shift in stride(from: 0, through: 56, by: 8) {
                bytes.append(UInt8((value >> UInt64(shift)) & 0xff))
            }
        }
        func appendSignedMagnitude(_ value: Int) {
            bytes.append(value < 0 ? 1 : 0)
            appendLE64(UInt64(value.magnitude))
        }
        func appendStringLength(_ string: String) {
            appendLE32(UInt32(string.utf8.count))
        }

        for record in records {
            bytes.append(symbolKindTransportOrdinal(record.kind))
            var flags: UInt8 = 0
            if record.isDataClass { flags |= 1 << 0 }
            if record.isSealedClass { flags |= 1 << 1 }
            if record.isValueClass { flags |= 1 << 2 }
            if record.isSuspend { flags |= 1 << 3 }
            if record.isInline { flags |= 1 << 4 }
            bytes.append(flags)
            appendSignedMagnitude(record.arity)

            bytes.append(record.declaredFieldCount == nil ? 0 : 1)
            appendSignedMagnitude(record.declaredFieldCount ?? 0)

            bytes.append(record.declaredInstanceSizeWords == nil ? 0 : 1)
            appendSignedMagnitude(record.declaredInstanceSizeWords ?? 0)

            bytes.append(record.superFQName == nil ? 0 : 1)
            appendStringLength(record.fqName)
            appendStringLength(record.superFQName ?? "")
            bytes.append(contentsOf: record.fqName.utf8)
            if let superFQName = record.superFQName {
                bytes.append(contentsOf: superFQName.utf8)
            }
        }

        // A deduplicated table cannot be larger than carrying every input
        // string plus one simple-name entry per record. The boost covers the
        // word-stream transport's output-capacity heuristic; it is not part of
        // the serialized format.
        let inputStringBytes = records.reduce(0) {
            $0 + $1.fqName.utf8.count + ($1.superFQName?.utf8.count ?? 0)
        }
        let byteUpperBound = 16 + records.count * 24 + 4 + records.count * 12 + inputStringBytes * 2
        guard let result = runScan(
            ReflectionMetadataSerializationInput(bytes: bytes, recordCount: UInt64(records.count)),
            capacityBoost: byteUpperBound / 8 + 64
        ), let byteCountWord = result.words.first,
              byteCountWord > 0,
              byteCountWord <= UInt64(Int.max)
        else { return nil }

        let byteCount = Int(byteCountWord)
        let packed = Array(result.words.dropFirst())
        guard packed.count >= (byteCount + 7) / 8 else { return nil }
        var output = Data()
        output.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = packed[index / 8]
            let shift = UInt64((index % 8) * 8)
            output.append(UInt8((word >> shift) & 0xff))
        }
        return output
    }

    /// Transport-only encoding of the `SymbolKind` cases in declaration order.
    /// The emitted metadata ordinal is fixed by Lean's serializer.
    static func symbolKindTransportOrdinal(_ kind: SymbolKind) -> UInt8 {
        kind.transportOrdinal
    }
}

// MARK: - LocalKClassCastName

extension LeanParser {
    static func localKClassCastOwner(
        for target: SemanticSymbol,
        range: SourceRange,
        anonymous: Bool,
        symbols: SymbolTable
    ) -> (id: SymbolID, ordinal: UInt64)? {
        var words: [UInt64] = [0]
        func appendDeclaration(
            _ id: SymbolID, parent: SymbolID, range: SourceRange, callable: Bool, anonymous: Bool
        ) {
            words.append(UInt64(bitPattern: Int64(id.rawValue)))
            words.append(UInt64(bitPattern: Int64(parent.rawValue)))
            words.append(UInt64(bitPattern: Int64(range.start.file.rawValue)))
            words.append(UInt64(bitPattern: Int64(range.start.offset)))
            words.append(UInt64(bitPattern: Int64(range.end.offset)))
            words.append(callable ? 1 : 0)
            words.append(anonymous ? 1 : 0)
        }

        appendDeclaration(target.id, parent: .invalid, range: range, callable: false, anonymous: anonymous)
        for candidate in symbols.allSymbols() {
            guard let candidateRange = candidate.declSite,
                  candidateRange.start.file == range.start.file else {
                continue
            }
            let callable = candidate.kind == .function || candidate.kind == .constructor
            let anonymousSibling = anonymous && symbols.isObjectLiteralSynthetic(candidate.id)
            guard callable || anonymousSibling else { continue }
            appendDeclaration(
                candidate.id,
                parent: callable ? symbols.parentSymbol(for: candidate.id) ?? .invalid : .invalid,
                range: candidateRange,
                callable: callable,
                anonymous: anonymousSibling
            )
        }

        let output = requireLeanResult(runScan(LocalKClassCastNameInput(words: words))).output
        if output == [1] { return nil }
        precondition(output.count == 3 && output[0] == 0, "Invalid Lean KClass cast owner")
        return (SymbolID(rawValue: Int32(Int64(bitPattern: output[1]))), output[2])
    }

    static func renderLocalKClassCastName(owner: [String], name: String, ordinal: UInt64) -> String? {
        var words: [UInt64] = [1, ordinal, UInt64(owner.count)]
        for component in owner {
            words.append(UInt64(component.utf8.count))
            words.append(contentsOf: component.utf8.lazy.map(UInt64.init))
        }
        words.append(UInt64(name.utf8.count))
        words.append(contentsOf: name.utf8.lazy.map(UInt64.init))

        let output = requireLeanResult(runScan(LocalKClassCastNameInput(words: words))).output
        if output == [1] { return nil }
        precondition(output.first == 0, "Invalid Lean KClass cast name")
        return String(decoding: output.dropFirst().map(UInt8.init), as: UTF8.self)
    }
}

// MARK: - VirtualCallABI

extension LeanParser {
    private static let virtualCallABIScalarBinding: VirtualCallABIScalar? = {
        VirtualCallABIScalar(resolve: resolveFeatureSymbol)
    }()

    static func virtualCallABIDecision(
        _ evidence: LeanVirtualCallABIPlanner.Evidence
    ) -> LeanVirtualCallABIPlanner.Decision? {
        guard let output = virtualCallABIScalarBinding?.call(VirtualCallABIInput(
            typeLoweringAvailable: evidence.typeLoweringAvailable,
            dispatchIsVTable: evidence.dispatchIsVTable,
            getterArityOne: evidence.getterArityOne,
            declaredPropertyAggregateResult: evidence.declaredPropertyAggregateResult,
            declaredFunctionAggregateResult: evidence.declaredFunctionAggregateResult,
            callSiteResultIsAggregate: evidence.callSiteResultIsAggregate,
            receiverThrowableMessageSlotMatches: evidence.receiverThrowableMessageSlotMatches,
            symbolThrowableMessageSlotMatches: evidence.symbolThrowableMessageSlotMatches,
            receiverAnyToStringSlotMatches: evidence.receiverAnyToStringSlotMatches,
            symbolIsAnyToString: evidence.symbolIsAnyToString,
            ownerAnyToStringSlotMatches: evidence.ownerAnyToStringSlotMatches
        )) else {
            return nil
        }
        return LeanVirtualCallABIPlanner.Decision(
            declaredAggregateResult: output.declaredAggregateResult,
            isThrowableMessageVirtualGetter: output.isThrowableMessageVirtualGetter,
            isAnyToStringRawABISlot: output.isAnyToStringRawABISlot,
            returnsAggregate: output.returnsAggregate
        )
    }
}

// MARK: - VirtualDispatch

extension LeanParser {
    typealias VirtualDispatchOwnerRoute = LeanBindings.VirtualDispatch.OwnerRoute
    typealias VirtualDispatchItableRoute = LeanBindings.VirtualDispatch.ItableRoute

    private static let virtualDispatchOwnerBinding = VirtualDispatchOwnerScalar(resolve: resolveFeatureSymbol)
    private static let virtualDispatchVtableBinding = VirtualDispatchVtableScalar(resolve: resolveFeatureSymbol)
    private static let virtualDispatchItableBinding = VirtualDispatchItableScalar(resolve: resolveFeatureSymbol)

    static func virtualDispatchOwner(_ input: VirtualDispatchOwnerInput) -> VirtualDispatchOwnerRoute {
        requireLeanResult(virtualDispatchOwnerBinding?.call(input)?.route)
    }

    static func virtualDispatchUsesVtable(_ input: VirtualDispatchVtableInput) -> Bool {
        requireLeanResult(virtualDispatchVtableBinding?.call(input)).useVtable
    }

    static func virtualDispatchItable(_ input: VirtualDispatchItableInput) -> VirtualDispatchItableRoute {
        requireLeanResult(virtualDispatchItableBinding?.call(input)?.route)
    }
}

// MARK: - VirtualFunctionReference

enum VirtualFunctionReferenceOwnerKind: UInt8, Equatable {
    case none = 0
    case classType = 1
    case interfaceType = 2
    case enumClass = 3
    case other = 4
}

struct VirtualFunctionReferenceFacts {
    var targetIsFunction: Bool
    var hasSignature: Bool
    var contextFree: Bool
    var hasNoExtensionReceiver: Bool
    var hasOwnerReceiverType: Bool
    var ownerKind: VirtualFunctionReferenceOwnerKind
    var parameterCountMatches: Bool
    var ownerIsSyntheticOrImported: Bool
    var isAddMember: Bool
    var hasSingleValueParameter: Bool
    var returnsBoolean: Bool
    var runtimeBackedListMemberAvailable: Bool
    var enumDispatchHelperAvailable: Bool
    var virtualDispatchAvailable: Bool
}

extension LeanParser {
    typealias VirtualFunctionReferencePlan = LeanBindings.VirtualFunctionReference.Plan

    private static let virtualFunctionReferenceScalarBinding = VirtualFunctionReferenceScalar(
        resolve: resolveFeatureSymbol
    )

    static func virtualFunctionReferencePlan(
        _ facts: VirtualFunctionReferenceFacts
    ) -> VirtualFunctionReferencePlan? {
        let ownerKind: LeanBindings.VirtualFunctionReference.OwnerKind = switch facts.ownerKind {
        case .none: .unavailable
        case .classType: .classType
        case .interfaceType: .interfaceType
        case .enumClass: .enumClass
        case .other: .other
        }
        return virtualFunctionReferenceScalarBinding?.call(VirtualFunctionReferenceInput(
            targetIsFunction: facts.targetIsFunction,
            hasSignature: facts.hasSignature,
            contextFree: facts.contextFree,
            hasNoExtensionReceiver: facts.hasNoExtensionReceiver,
            hasOwnerReceiverType: facts.hasOwnerReceiverType,
            ownerKind: ownerKind,
            parameterCountMatches: facts.parameterCountMatches,
            ownerIsSyntheticOrImported: facts.ownerIsSyntheticOrImported,
            isAddMember: facts.isAddMember,
            hasSingleValueParameter: facts.hasSingleValueParameter,
            returnsBoolean: facts.returnsBoolean,
            runtimeBackedListMemberAvailable: facts.runtimeBackedListMemberAvailable,
            enumDispatchHelperAvailable: facts.enumDispatchHelperAvailable,
            virtualDispatchAvailable: facts.virtualDispatchAvailable
        ))?.plan
    }
}

// MARK: - CallableReflectionParameterPlan

extension LeanParser {
    static func callableReflectionParameterPlan(_ input: [UInt64], parameterCount: Int) -> [UInt64]? {
        guard parameterCount >= 0 else { return nil }
        let (rows, overflow) = parameterCount.multipliedReportingOverflow(by: 6)
        let (capacity, capacityOverflow) = rows.addingReportingOverflow(2)
        guard !overflow, !capacityOverflow,
              let result = runScan(
                  CallableReflectionParametersInput(values: input),
                  capacityBoost: capacity
              ), result.valid != 0,
              result.output.count == rows
        else { return nil }
        return result.output
    }
}

// MARK: - LayoutKeySlots

extension LeanParser {
    struct LayoutKeySlotPair: Equatable {
        var keyStart: Int
        var keyEnd: Int
        var slot: Int
    }

    enum LayoutKeySlotWarningReason: Int, Equatable {
        case missingAt = 1
        case trailingAt = 2
        case integerConversion = 3
        case emptyKey = 4
    }

    struct LayoutKeySlotWarning: Equatable {
        var entryStart: Int
        var entryEnd: Int
        var reason: LayoutKeySlotWarningReason
    }

    struct LayoutKeySlotParse: Equatable {
        var pairs: [LayoutKeySlotPair]
        var warnings: [LayoutKeySlotWarning]
    }

    private static func signedInteger(negative: UInt64, magnitude: UInt64) -> Int? {
        if negative == 0 {
            guard magnitude <= UInt64(Int.max) else { return nil }
            return Int(magnitude)
        }
        let minimumMagnitude = UInt64(Int.max) + 1
        if magnitude == minimumMagnitude { return Int.min }
        guard magnitude <= UInt64(Int.max) else { return nil }
        return -Int(magnitude)
    }

    static func parseLayoutKeySlots(_ bytes: [UInt8], separator: UInt8) -> LayoutKeySlotParse? {
        guard let result = runScan(
            LayoutKeySlotsInput(bytes: bytes, separator: UInt64(separator)),
            capacityBoost: 2 + bytes.count * 4
        ) else { return nil }
        let output = result.words
        guard output.count >= 2 else { return nil }
        let wordCount = output.count
        let pairCount = Int(output[0])
        let warningCount = Int(output[1])
        guard pairCount >= 0, warningCount >= 0,
              wordCount == 2 + pairCount * 4 + warningCount * 3
        else { return nil }

        var cursor = 2
        var pairs: [LayoutKeySlotPair] = []
        pairs.reserveCapacity(pairCount)
        for _ in 0 ..< pairCount {
            let keyStart = Int(output[cursor])
            let keyEnd = Int(output[cursor + 1])
            guard keyStart >= 0, keyStart < keyEnd, keyEnd <= bytes.count,
                  let slot = signedInteger(negative: output[cursor + 2], magnitude: output[cursor + 3])
            else { return nil }
            pairs.append(LayoutKeySlotPair(keyStart: keyStart, keyEnd: keyEnd, slot: slot))
            cursor += 4
        }

        var warnings: [LayoutKeySlotWarning] = []
        warnings.reserveCapacity(warningCount)
        for _ in 0 ..< warningCount {
            let entryStart = Int(output[cursor])
            let entryEnd = Int(output[cursor + 1])
            guard entryStart >= 0, entryStart < entryEnd, entryEnd <= bytes.count,
                  let reason = LayoutKeySlotWarningReason(rawValue: Int(output[cursor + 2]))
            else { return nil }
            warnings.append(LayoutKeySlotWarning(entryStart: entryStart, entryEnd: entryEnd, reason: reason))
            cursor += 3
        }
        return LayoutKeySlotParse(pairs: pairs, warnings: warnings)
    }

    enum ImportedNominalLayoutValueKind: UInt8 {
        case dimension = 0
        case legacySlots = 1
        case vtableSlots = 2
    }

    static func validateImportedNominalLayoutValue(
        _ value: Substring,
        kind: ImportedNominalLayoutValueKind,
        maximum: Int
    ) -> Bool? {
        guard maximum >= 0 else { return nil }
        // An ASCII scalar inside a larger grapheme was not a standalone Swift Character delimiter.
        let bytes = value.utf8.allSatisfy { $0 < 0x80 }
            ? Array(value.utf8)
            : value.map { $0.asciiValue ?? 0x80 }
        guard let result = runScan(
            ImportedNominalLayoutValidationInput(
                bytes: bytes,
                kind: UInt64(kind.rawValue),
                maximum: UInt64(maximum)
            ),
            capacityBoost: 2
        ), result.valid != 0, result.accepted <= 1 else { return nil }
        return result.accepted == 1
    }
}

// MARK: - KIRDefaultFieldInitializer

extension LeanParser {
    private static let defaultFieldInitializerScalarBinding = KIRDefaultFieldInitializerScalar(
        resolve: resolveFeatureSymbol
    )

    static func isDefaultFieldValue(_ input: KIRDefaultFieldInitializerInput) -> Bool? {
        defaultFieldInitializerScalarBinding?.call(input)?.shouldOmit
    }
}

// MARK: - RuntimeSupport

extension LeanParser {
    struct RuntimeArrayComponentPlan {
        fileprivate(set) var reifiedParameter: SymbolID?
        fileprivate(set) var classifiers: [TypeID] = []
    }

    private typealias ComponentQuery = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> UInt64
    private typealias EmitComponent = @convention(c) (UnsafeMutableRawPointer, UInt8, UInt32) -> Void
    private typealias PlanArrayComponent = @convention(c) (
        UnsafeMutableRawPointer, UInt32, UInt32, UInt8, ComponentQuery, EmitComponent
    ) -> Int32
    private typealias ProjectArrayComponent = @convention(c) (UInt64, UInt32) -> UInt64

    private static let arrayComponentPlanEntry = featureSymbol(
        "kswiftk_lean_parser_array_component_plan", as: PlanArrayComponent.self
    )
    private static let arrayComponentProjectionEntry = featureSymbol(
        "kswiftk_lean_parser_array_component_project", as: ProjectArrayComponent.self
    )

    private struct ArrayComponentIO {
        let sema: SemaModule
        let interner: StringInterner
        var plan = RuntimeArrayComponentPlan()

        func query(_ operation: UInt8, _ id: UInt32) -> UInt64 {
            let rawID = Int32(bitPattern: id)
            let type = TypeID(rawValue: rawID)
            let symbol = SymbolID(rawValue: rawID)
            switch operation {
            case 0:
                return UInt64(UInt32(bitPattern: sema.types.makeNonNullable(type).rawValue))
            case 1:
                guard case let .typeParam(parameter) = sema.types.kind(of: type) else { return 0 }
                return (1 << 32) | UInt64(UInt32(bitPattern: parameter.symbol.rawValue))
            case 2:
                return sema.symbols.symbol(symbol)?.flags.contains(.reifiedTypeParameter) == true ? 1 : 0
            case 3:
                guard let firstBound = sema.symbols.typeParameterUpperBound(for: symbol) else { return 0 }
                return (1 << 32) | UInt64(UInt32(bitPattern: firstBound.rawValue))
            case 4:
                return LeanParser.encodeArrayProjection(referenceArrayComponentProjection(type, sema: sema, interner: interner))
            default:
                preconditionFailure("Unknown Lean array component query")
            }
        }
    }

    private static func encodeArrayProjection(_ projection: TypeArg?) -> UInt64 {
        switch projection {
        case .none: return 0
        case let .invariant(type): return (1 << 32) | UInt64(UInt32(bitPattern: type.rawValue))
        case let .out(type): return (2 << 32) | UInt64(UInt32(bitPattern: type.rawValue))
        case .in: return 3 << 32
        case .star: return 4 << 32
        }
    }

    static func runtimeArrayProjectedElement(_ projection: TypeArg, anyType: TypeID) -> TypeID {
        guard let project = arrayComponentProjectionEntry else {
            preconditionFailure("Lean array component projection is unavailable")
        }
        let result = project(encodeArrayProjection(projection), UInt32(bitPattern: anyType.rawValue))
        precondition(result >> 32 == 1, "Lean array component projection failed")
        return TypeID(rawValue: Int32(truncatingIfNeeded: result))
    }

    static func runtimeArrayComponentPlan(
        for type: TypeID, useReifiedToken: Bool, sema: SemaModule, interner: StringInterner
    ) -> RuntimeArrayComponentPlan {
        guard let compute = arrayComponentPlanEntry else {
            preconditionFailure("Lean array component planning is unavailable")
        }
        var io = ArrayComponentIO(sema: sema, interner: interner)
        let success = withUnsafeMutablePointer(to: &io) { context in
            compute(
                UnsafeMutableRawPointer(context), UInt32(bitPattern: type.rawValue),
                UInt32(bitPattern: sema.types.anyType.rawValue), useReifiedToken ? 1 : 0,
                { context, operation, id in
                    context.assumingMemoryBound(to: ArrayComponentIO.self).pointee.query(operation, id)
                },
                { context, reified, id in
                    let state = context.assumingMemoryBound(to: ArrayComponentIO.self)
                    if reified != 0 {
                        state.pointee.plan.reifiedParameter = SymbolID(rawValue: Int32(bitPattern: id))
                    } else {
                        state.pointee.plan.classifiers.append(TypeID(rawValue: Int32(bitPattern: id)))
                    }
                }
            )
        }
        precondition(success == 1, "Lean array component planning failed")
        return io.plan
    }
}

package struct LeanRuntimeObjectNamedPath: Equatable {
    package let name: String
    package let path: String

    package init(name: String, path: String) {
        self.name = name
        self.path = path
    }
}

package struct LeanRuntimeObjectABIEvidence: Equatable {
    package let primaryBuildObjects: [String]
    package let secondaryBuildObjects: [String]
    package let flatObjects: [LeanRuntimeObjectNamedPath]

    package init(
        primaryBuildObjects: [String],
        secondaryBuildObjects: [String],
        flatObjects: [LeanRuntimeObjectNamedPath]
    ) {
        self.primaryBuildObjects = primaryBuildObjects
        self.secondaryBuildObjects = secondaryBuildObjects
        self.flatObjects = flatObjects
    }
}

package struct LeanRuntimeObjectProductDirectoryEvidence: Equatable {
    package let name: String
    package let objects: [String]
    package let abi: LeanRuntimeObjectABIEvidence

    package init(name: String, objects: [String], abi: LeanRuntimeObjectABIEvidence) {
        self.name = name
        self.objects = objects
        self.abi = abi
    }
}

package struct LeanRuntimeObjectSearchRootEvidence: Equatable {
    package let directObjects: [String]
    package let directABI: LeanRuntimeObjectABIEvidence
    package let productDirectories: [LeanRuntimeObjectProductDirectoryEvidence]

    package init(
        directObjects: [String],
        directABI: LeanRuntimeObjectABIEvidence,
        productDirectories: [LeanRuntimeObjectProductDirectoryEvidence]
    ) {
        self.directObjects = directObjects
        self.directABI = directABI
        self.productDirectories = productDirectories
    }
}

package struct LeanRuntimeObjectWholeModuleEvidence: Equatable {
    package let objects: [LeanRuntimeObjectNamedPath]
    package let abi: LeanRuntimeObjectABIEvidence

    package init(objects: [LeanRuntimeObjectNamedPath], abi: LeanRuntimeObjectABIEvidence) {
        self.objects = objects
        self.abi = abi
    }
}

package func discoverRuntimeObjectPathsWithLean(
    roots: [LeanRuntimeObjectSearchRootEvidence],
    wholeModule: LeanRuntimeObjectWholeModuleEvidence?
) -> [String] {
    requireLeanResult(LeanParser.runtimeObjectDiscovery(roots: roots, wholeModule: wholeModule))
}

extension LeanParser {
    private static let runtimeObjectDiscoveryEntry = featureSymbol(
        "kswiftk_lean_parser_runtime_object_discovery", as: WordPlan.self
    )

    static func runtimeObjectDiscovery(
        roots: [LeanRuntimeObjectSearchRootEvidence],
        wholeModule: LeanRuntimeObjectWholeModuleEvidence?
    ) -> [String]? {
        guard let entry = runtimeObjectDiscoveryEntry else { return nil }
        var input: [UInt64] = [UInt64(roots.count)]

        func appendPath(_ path: String, to words: inout [UInt64]) {
            let bytes = Array(path.utf8)
            words.append(UInt64(bytes.count))
            words.append(contentsOf: bytes.map(UInt64.init))
        }

        func appendPaths(_ paths: [String], to words: inout [UInt64]) {
            words.append(UInt64(paths.count))
            for path in paths {
                appendPath(path, to: &words)
            }
        }

        func appendNamedPaths(_ paths: [LeanRuntimeObjectNamedPath], to words: inout [UInt64]) {
            words.append(UInt64(paths.count))
            for candidate in paths {
                appendPath(candidate.name, to: &words)
                appendPath(candidate.path, to: &words)
            }
        }

        func appendABI(_ abi: LeanRuntimeObjectABIEvidence, to words: inout [UInt64]) {
            appendPaths(abi.primaryBuildObjects, to: &words)
            appendPaths(abi.secondaryBuildObjects, to: &words)
            appendNamedPaths(abi.flatObjects, to: &words)
        }

        for root in roots {
            appendPaths(root.directObjects, to: &input)
            appendABI(root.directABI, to: &input)
            input.append(UInt64(root.productDirectories.count))
            for directory in root.productDirectories {
                appendPath(directory.name, to: &input)
                appendPaths(directory.objects, to: &input)
                appendABI(directory.abi, to: &input)
            }
        }

        if let wholeModule {
            input.append(1)
            appendNamedPaths(wholeModule.objects, to: &input)
            appendABI(wholeModule.abi, to: &input)
        } else {
            input.append(0)
        }

        var output = [UInt64](repeating: 0, count: input.count + 8)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                guard let inputBase = inputBuffer.baseAddress, let outputBase = outputBuffer.baseAddress else {
                    return UInt64.max
                }
                return entry(inputBase, inputBuffer.count, outputBase, outputBuffer.count)
            }
        }
        guard written != UInt64.max, written >= 1, written <= UInt64(output.count) else { return nil }
        let count = Int(written)
        guard output[0] <= UInt64(Int.max) else { return nil }
        let pathCount = Int(output[0])
        var offset = 1
        var paths: [String] = []
        paths.reserveCapacity(pathCount)
        for _ in 0 ..< pathCount {
            guard offset < count,
                  output[offset] <= UInt64(Int.max)
            else { return nil }
            let byteCount = Int(output[offset])
            offset += 1
            guard byteCount <= count - offset else { return nil }
            var bytes: [UInt8] = []
            bytes.reserveCapacity(byteCount)
            for index in offset ..< offset + byteCount {
                guard output[index] <= 255 else { return nil }
                bytes.append(UInt8(output[index]))
            }
            paths.append(String(decoding: bytes, as: UTF8.self))
            offset += byteCount
        }
        guard offset == count else { return nil }
        return paths
    }
}

extension LeanParser {
    private static let runtimePackageRootPlanEntry = featureSymbol(
        "kswiftk_lean_parser_runtime_package_root_plan",
        as: RuntimePackageRootPlan.self
    )

    private typealias RuntimePackageRootPlan = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    static func runtimePackageRootPlan(_ input: [UInt64], outputCapacity: Int) -> [UInt64]? {
        guard let entry = runtimePackageRootPlanEntry, !input.isEmpty, outputCapacity > 0 else { return nil }
        var output = [UInt64](repeating: UInt64.max, count: outputCapacity)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count <= UInt64(output.count) else { return nil }
        return Array(output.prefix(Int(count)))
    }
}

struct RuntimeReflectionRecordPolicy: Sendable {
    enum RecordInputs: UInt64 {
        case none, nominal, function, constructor
    }

    enum SignatureLookup: UInt64 {
        case materialize, knownOnly
    }

    enum AritySource: UInt64 {
        case zero, signature, index
    }

    struct CallableProjection {
        let aritySource: AritySource
        let isSuspend: Bool
        let isInline: Bool
    }

    private let inputs: [RecordInputs]
    private let signatureLookups: [SignatureLookup]
    private let projections: [CallableProjection]

    fileprivate init(words: [UInt64], kindCount: Int) {
        let lookupCount = 2
        let projectionCount = 32
        precondition(words.count == kindCount + lookupCount + projectionCount)
        inputs = words.prefix(kindCount).map { RecordInputs(rawValue: $0)! }
        signatureLookups = words.dropFirst(kindCount).prefix(lookupCount).map { SignatureLookup(rawValue: $0)! }
        projections = words.suffix(projectionCount).map { word in
            CallableProjection(
                aritySource: AritySource(rawValue: word & 3)!,
                isSuspend: word & 4 != 0,
                isInline: word & 8 != 0
            )
        }
    }

    func recordInputs(for kind: SymbolKind) -> RecordInputs {
        inputs[Int(LeanParser.symbolKindTransportOrdinal(kind))]
    }

    func signatureLookup(hasIndex: Bool) -> SignatureLookup {
        signatureLookups[hasIndex ? 1 : 0]
    }

    func callableProjection(
        hasIndex: Bool,
        hasSignature: Bool,
        signatureSuspend: Bool,
        symbolSuspend: Bool,
        inlineSymbol: Bool
    ) -> CallableProjection {
        let row = (hasIndex ? 1 : 0)
            | (hasSignature ? 2 : 0)
            | (signatureSuspend ? 4 : 0)
            | (symbolSuspend ? 8 : 0)
            | (inlineSymbol ? 16 : 0)
        return projections[row]
    }
}

extension LeanParser {
    // The finite policy table avoids crossing the Lean bridge for every reflected symbol.
    static let runtimeReflectionRecordPolicy: RuntimeReflectionRecordPolicy = {
        let kindCount = Int(symbolKindTransportOrdinal(.label)) + 1
        guard let result = runScan(RuntimeReflectionRecordInput(kindCount: UInt64(kindCount))) else {
            preconditionFailure("Failed to load Lean runtime reflection record policy")
        }
        return RuntimeReflectionRecordPolicy(words: result.words, kindCount: kindCount)
    }()
}

extension LeanParser {
    static func runtimeVariantSelection(_ input: [UInt64]) -> (found: Bool, position: Int)? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(RuntimeVariantInput(words: Array(input.dropFirst()))) else { return nil }
        guard result.status <= 1, result.position <= UInt64(Int.max) else { return nil }
        return (result.status == 1, Int(result.position))
    }
}

// MARK: - RuntimeBuiltinCallee

extension LeanParser {
    private static let runtimeBuiltinCalleeScalarBinding: RuntimeBuiltinCalleeScalar? = {
        RuntimeBuiltinCalleeScalar(resolve: resolveFeatureSymbol)
    }()

    static func runtimeBuiltinCalleeDecision(
        calleeKind: LeanBindings.RuntimeBuiltinKind,
        argumentCount: UInt8,
        firstArgumentKind: LeanBindings.RuntimeBuiltinArgumentKind,
        secondArgumentKind: LeanBindings.RuntimeBuiltinArgumentKind
    ) -> LeanBindings.RuntimeBuiltinCalleeDecision? {
        runtimeBuiltinCalleeScalarBinding?.call(
            RuntimeBuiltinCalleeInput(
                calleeKind: calleeKind,
                argumentCount: argumentCount,
                firstArgumentKind: firstArgumentKind,
                secondArgumentKind: secondArgumentKind
            )
        )?.decision
    }
}

// MARK: - RuntimeFactorySignature

extension LeanParser {
    static func runtimeFactorySignatureMatches(
        functionParameters: [Bool],
        abiParameters: [RuntimeABIParameter]
    ) -> Bool {
        var words = functionParameters.map { UInt64($0 ? 1 : 0) }
        for parameter in abiParameters {
            let kind: UInt64 = switch parameter.type {
            case .intptr: 1
            case .nullableConstUInt8Pointer: 2
            default: 0
            }
            let name = parameter.name.precomposedStringWithCanonicalMapping.utf8
            words.append(kind)
            words.append(UInt64(name.count))
            words.append(contentsOf: name.map(UInt64.init))
        }
        guard let result = runScan(RuntimeFactorySignatureInput(
            words: words,
            logicalCount: UInt64(functionParameters.count)
        )), result.valid else {
            preconditionFailure("Lean runtime factory signature matcher rejected its input")
        }
        return result.isMatch
    }
}

// MARK: - StringRuntimeDispatch

extension LeanParser {
    static func stringRuntimeCall(memberName: String, arity: Int) -> MemberRuntimeCallSpec? {
        let result = requireLeanResult(runScan(StringRuntimeDispatchInput(
            member: Array(memberName.utf8),
            arity: UInt64(bitPattern: Int64(arity))
        )))
        guard !result.linkNameBytes.isEmpty else { return nil }
        return MemberRuntimeCallSpec(
            runtimeLinkName: String(decoding: result.linkNameBytes.map(UInt8.init), as: UTF8.self),
            canThrow: result.canThrow
        )
    }
}

// MARK: - StringTemplateLowering

extension LeanParser {
    enum StringTemplateStep {
        case literal(Int)
        case interpolate(Int)
        case empty
        case useFirst
        case concatenate(Int)
    }

    typealias StringTemplateConversion = LeanBindings.StringTemplateLowering.Conversion

    static func stringTemplatePlan(_ parts: [StringTemplatePart]) -> [StringTemplateStep]? {
        let kinds: [UInt8] = parts.map {
            switch $0 {
            case .literal: 0
            case .expression: 1
            }
        }
        guard let words = runScan(
            StringTemplateLoweringInput(bytes: kinds), capacityBoost: 4 * kinds.count
        )?.words, words.count.isMultiple(of: 2) else { return nil }

        var steps: [StringTemplateStep] = []
        steps.reserveCapacity(words.count / 2)
        for offset in stride(from: 0, to: words.count, by: 2) {
            let index = words[offset + 1]
            switch words[offset] {
            case 0 where index < UInt64(parts.count): steps.append(.literal(Int(index)))
            case 1 where index < UInt64(parts.count): steps.append(.interpolate(Int(index)))
            case 2: steps.append(.empty)
            case 3: steps.append(.useFirst)
            case 4 where index < UInt64(parts.count): steps.append(.concatenate(Int(index)))
            default: return nil
            }
        }
        return steps
    }

    static func stringTemplateConversion(
        valueType: TypeID?,
        stringType: TypeID,
        types: TypeSystem
    ) -> StringTemplateConversion? {
        let input = StringTemplateConversionInput(
            hasType: valueType != nil,
            exactString: valueType == stringType,
            stringBase: valueType.map { types.makeNonNullable($0) == stringType } ?? false,
            nullable: valueType.map { types.nullability(of: $0) != .nonNull } ?? false
        )
        return runWordBatch([input])?.first?.kind
    }
}


// MARK: - InterpreterCallee

typealias InterpreterCalleeKind = LeanBindings.InterpreterCallee.Callee

extension LeanParser {
    static func interpreterCallee(
        hasBody: Bool,
        linkName: String,
        symbolName: [String],
        signature: FunctionSignature?,
        stringType: TypeID
    ) -> InterpreterCalleeKind? {
        // Match the former Swift Character boundaries around ASCII names and markers.
        var bytes = linkName.map { $0.asciiValue ?? 0 }
        let linkNameLength = bytes.count
        bytes.append(contentsOf: symbolName.joined(separator: ".").map { $0.asciiValue ?? 0 })
        return runScan(InterpreterCalleeInput(
            bytes: bytes,
            linkNameLength: UInt64(linkNameLength),
            namePartCount: UInt64(symbolName.count),
            hasBody: hasBody,
            hasSignature: signature != nil,
            hasReceiver: signature?.receiverType != nil,
            contextReceiverCount: UInt64(signature?.contextReceiverTypes.count ?? 0),
            parameterCount: UInt64(signature?.parameterTypes.count ?? 0),
            firstParameterType: UInt64(UInt32(bitPattern: signature?.parameterTypes.first?.rawValue ?? 0)),
            stringType: UInt64(UInt32(bitPattern: stringType.rawValue))
        ))?.kind
    }
}


// MARK: - ConsolePrintPrimitive

extension LeanParser {
    static func consolePrintPrimitive(
        for argument: KIRExprID, in instructions: [KIRInstruction], interner: StringInterner
    ) -> PrimitiveType? {
        var indexes: [KIRExprID: UInt64] = [argument: 0]
        func index(of expression: KIRExprID) -> UInt64 {
            if let index = indexes[expression] {
                return index
            }
            let index = UInt64(indexes.count)
            indexes[expression] = index
            return index
        }

        var words: [UInt64] = []
        for instruction in instructions {
            switch instruction {
            case let .copy(from, to):
                words.append(contentsOf: [index(of: to), 0, index(of: from)])
            case let .call(_, callee, _, result?, _, _, _, _):
                let name = interner.resolve(callee).utf8
                words.append(contentsOf: [index(of: result), 1, UInt64(name.count)])
                words.append(contentsOf: name.lazy.map(UInt64.init))
            default:
                break
            }
        }

        guard let result = runScan(ConsolePrintPrimitiveInput(words: words, nodeCount: UInt64(indexes.count))) else {
            preconditionFailure("Lean console print primitive inference is unavailable")
        }
        switch result.primitive {
        case nil: return nil
        case .boolean: return .boolean
        case .char: return .char
        case .int: return .int
        case .long: return .long
        case .float: return .float
        case .double: return .double
        case .ulong: return .ulong
        case .byte: return .byte
        case .short: return .short
        }
    }
}


// MARK: - SyntheticSymbolScheme

extension LeanParser {
    static func syntheticSymbolEncode(kind: Int, originalSign: Int, magnitude: UInt64) -> UInt64? {
        guard let result = runScan(SyntheticSymbolSchemeInput(
            mode: 0,
            kind: UInt64(kind),
            originalSign: UInt64(originalSign),
            magnitude: magnitude
        ), capacityBoost: 2), result.words.count == 2, result.words[0] == 1,
              result.words[1] <= UInt64(Int32.max)
        else { return nil }
        return result.words[1]
    }

    static func syntheticSymbolDecode(sign: Int, magnitude: UInt64) -> (kind: Int, originalSign: Int, magnitude: Int)? {
        guard let result = runScan(SyntheticSymbolSchemeInput(
            mode: 1,
            kind: 0,
            originalSign: UInt64(sign),
            magnitude: magnitude
        ), capacityBoost: 4), result.words.count == 4, result.words[0] == 1,
              result.words[1] <= 8, result.words[2] <= 1, result.words[3] <= UInt64(Int32.max)
        else { return nil }
        return (kind: Int(result.words[1]), originalSign: Int(result.words[2]), magnitude: Int(result.words[3]))
    }
}
