import Foundation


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
