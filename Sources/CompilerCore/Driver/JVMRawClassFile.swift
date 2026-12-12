import Foundation

/// A classfile constant pool kept as raw entries, so a cloned method can keep
/// every original constant index.
public struct JVMRawConstantPool: Sendable {
    /// Entry bytes (tag included) by constant index. Index 0 and the second
    /// slot of a long/double entry are empty.
    public private(set) var entries: [Data] = [Data()]
    private var reifiedScanEntries: [UInt64] = [0]

    private var referencePlan: JVMRawConstantPoolPlanResult?

    struct Invalid: Error {}

    public init() {}

    /// Parses `constant_pool_count` and the entries that follow it at `offset`.
    /// Returns the offset of the first byte after the pool.
    public static func parse(_ bytes: [UInt8], at start: Int) throws -> (pool: JVMRawConstantPool, end: Int) {
        var offset = start
        func need(_ count: Int) throws {
            guard count >= 0, offset + count <= bytes.count else { throw Invalid() }
        }
        try need(2)
        let count = Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
        offset += 2
        var pool = JVMRawConstantPool()
        var prefixes: [UInt64] = [0]
        var index = 1
        while index < count {
            try need(1)
            let tag = bytes[offset]
            let size: Int
            switch tag {
            case 1:
                try need(3)
                size = 3 + (Int(bytes[offset + 1]) << 8 | Int(bytes[offset + 2]))
            case 3, 4, 9, 10, 11, 12, 17, 18: size = 5
            case 5, 6: size = 9
            case 7, 8, 16, 19, 20: size = 3
            case 15: size = 4
            default: throw Invalid()
            }
            try need(size)
            let entry = bytes[offset..<offset + size]
            pool.entries.append(Data(entry))
            pool.reifiedScanEntries.append(Self.reifiedScanEntry(entry, tag: tag))
            // The Lean input keeps the tag in bits 32–39, followed by the first four bytes.
            var prefix: UInt64 = 0
            for (position, byte) in bytes[offset..<offset + min(size, 5)].enumerated() {
                prefix |= UInt64(byte) << ((4 - position) * 8)
            }
            prefixes.append(prefix)
            offset += size
            index += 1
            if tag == 5 || tag == 6 {
                guard index < count else { throw Invalid() }
                pool.entries.append(Data())
                pool.reifiedScanEntries.append(0)
                prefixes.append(0)
                index += 1
            }
        }
        if prefixes.count > 1 {
            let plan = requireLeanResult(LeanParser.runScan(JVMRawConstantPoolPlanInput(prefixes: prefixes)))
            precondition(plan.references.count == prefixes.count)
            pool.referencePlan = plan
        }
        return (pool, offset)
    }

    fileprivate func scanReifiedBody(_ code: [UInt8]) -> JVMReifiedBodyScanResult? {
        let words = code.map(UInt64.init) + reifiedScanEntries
        return LeanParser.runScan(
            JVMReifiedBodyScanInput(words: words, codeSize: UInt64(code.count)),
            capacityBoost: 2 * (code.count / 3)
        )
    }

    private static func reifiedScanEntry(_ entry: ArraySlice<UInt8>, tag: UInt8) -> UInt64 {
        let payload: UInt64
        switch tag {
        case 1:
            switch String(decoding: entry.dropFirst(3), as: UTF8.self) {
            case JVMReifiedBody.markerOwner: payload = 1
            case JVMReifiedBody.markerName: payload = 2
            case JVMReifiedBody.needClassReificationName: payload = 3
            default: payload = 0
            }
        case 3, 7...12:
            payload = entry.dropFirst().reduce(0) { ($0 << 8) | UInt64($1) }
        default:
            return 0
        }
        return UInt64(tag) << 32 | payload
    }

    public var count: Int { entries.count }

    private enum ReferenceKind: UInt64 {
        case utf8 = 1
        case className = 7
        case string = 8
        case member = 9
    }

    private func referenceWord(_ index: Int, kind: ReferenceKind) -> UInt64? {
        guard let plan = referencePlan, plan.references.indices.contains(index) else { return nil }
        let word = plan.references[index]
        return word >> 48 == kind.rawValue ? word : nil
    }

    private func decodeUTF8(_ index: Int) -> String? {
        guard let plan = referencePlan, entries.indices.contains(index) else { return nil }
        return String(decoding: entries[index].dropFirst(Int(plan.dataOffset)), as: UTF8.self)
    }

    private func resolveText(_ index: Int, kind: ReferenceKind) -> String? {
        guard let word = referenceWord(index, kind: kind) else { return nil }
        return decodeUTF8(Int(UInt16(truncatingIfNeeded: word)))
    }

    public func utf8(_ index: Int) -> String? {
        resolveText(index, kind: .utf8)
    }

    public func className(_ index: Int) -> String? {
        resolveText(index, kind: .className)
    }

    public func string(_ index: Int) -> String? {
        resolveText(index, kind: .string)
    }

    public func integer(_ index: Int) -> Int32? {
        guard entries.indices.contains(index), entries[index].first == 3 else { return nil }
        let data = entries[index]
        let base = data.startIndex + 1
        let raw = UInt32(data[base]) << 24 | UInt32(data[base + 1]) << 16 | UInt32(data[base + 2]) << 8 | UInt32(data[base + 3])
        return Int32(bitPattern: raw)
    }

    /// Owner, name and descriptor of a field/method/interface-method reference.
    public func memberReference(_ index: Int) -> (owner: String, name: String, descriptor: String)? {
        guard let word = referenceWord(index, kind: .member),
              let owner = decodeUTF8(Int(UInt16(truncatingIfNeeded: word >> 32))),
              let name = decodeUTF8(Int(UInt16(truncatingIfNeeded: word >> 16))),
              let descriptor = decodeUTF8(Int(UInt16(truncatingIfNeeded: word))) else { return nil }
        return (owner, name, descriptor)
    }
}

/// Instruction-level reading of JVM bytecode.
public enum JVMBytecode {
    public static let nop: UInt8 = 0x00
    public static let invokestatic: UInt8 = 0xB8
    public static let invokedynamic: UInt8 = 0xBA

    /// The byte length of the instruction at `pc`, or nil if `code` is malformed.
    public static func length(of code: [UInt8], at pc: Int) -> Int? {
        guard code.indices.contains(pc) else { return nil }
        let alignedStart = pc & ~3
        // A switch at pc can read through the last byte of its aligned header.
        let header = code[alignedStart..<min(code.count, alignedStart + 16)]
        let input = JVMInstructionLengthScanInput(
            code: header.map(UInt64.init),
            pc: UInt64(pc - alignedStart),
            codeSize: UInt64(code.count - alignedStart)
        )
        guard let result = LeanParser.runScan(input), result.length != 0 else { return nil }
        return Int(result.length)
    }
}

/// A method's `Code` attribute, with the parts needed to clone it.
public struct JVMRawCode: Sendable {
    public var maxStack: UInt16
    public var maxLocals: UInt16
    public var code: [UInt8]
    public var exceptions: [(start: UInt16, end: UInt16, handler: UInt16, type: UInt16)]
    public var stackMapTable: Data?

    struct Invalid: Error {}

    /// True when any stack map frame records a `null` stack or local type.
    public var stackMapHasNull: Bool {
        guard let table = stackMapTable else { return false }
        let bytes = [UInt8](table)
        var offset = 0
        func u1() -> Int? { guard offset < bytes.count else { return nil }; defer { offset += 1 }; return Int(bytes[offset]) }
        func u2() -> Int? { guard let high = u1(), let low = u1() else { return nil }; return high << 8 | low }
        // Returns true for a Null entry, nil on malformed input.
        func verificationType() -> Bool? {
            guard let tag = u1() else { return nil }
            if tag == 7 || tag == 8 { return u2() == nil ? nil : false }
            return tag == 5
        }
        guard let count = u2() else { return true }
        for _ in 0..<count {
            guard let type = u1() else { return true }
            var types = 0
            switch type {
            case 0...63: break
            case 64...127: types = 1
            case 247: guard u2() != nil else { return true }; types = 1
            case 248...251: guard u2() != nil else { return true }
            case 252...254: guard u2() != nil else { return true }; types = type - 251
            case 255:
                guard u2() != nil, let locals = u2() else { return true }
                for _ in 0..<locals { guard let isNull = verificationType() else { return true }; if isNull { return true } }
                guard let stack = u2() else { return true }
                for _ in 0..<stack { guard let isNull = verificationType() else { return true }; if isNull { return true } }
            default: return true
            }
            for _ in 0..<types { guard let isNull = verificationType() else { return true }; if isNull { return true } }
        }
        return false
    }

    /// Parses the attribute payload that starts at `offset` (after the attribute header).
    static func parse(_ bytes: [UInt8], at start: Int, size: Int, pool: JVMRawConstantPool) throws -> JVMRawCode {
        guard let layout = LeanParser.scanJVMRawCode(bytes, at: start, size: size, pool: pool) else { throw Invalid() }
        return JVMRawCode(
            maxStack: layout.maxStack, maxLocals: layout.maxLocals, code: Array(bytes[layout.code]),
            exceptions: layout.exceptions, stackMapTable: layout.stackMap.map { Data(bytes[$0]) }
        )
    }
}

/// A classpath method whose bytecode carries `reifiedOperationMarker` calls.
/// The class bytes are shared (copy-on-write) with the reader.
public struct JVMReifiedBody: Sendable {
    public static let markerName = "reifiedOperationMarker"
    public static let needClassReificationName = "needClassReification"
    public static let markerOwner = "kotlin/jvm/internal/Intrinsics"

    public let classBytes: [UInt8]
    public let codeOffset: Int
    public let codeSize: Int

    /// One `iconst op; ldc "T"; invokestatic reifiedOperationMarker; <placeholder>` sequence.
    public struct Site: Sendable {
        public let start: Int
        /// First byte after the placeholder instruction that follows the marker.
        public let end: Int
        public let operation: Int
        public let identifier: String
        public let placeholderOpcode: UInt8
    }

    public struct Analysis: Sendable {
        public let pool: JVMRawConstantPool
        public let code: JVMRawCode
        public let sites: [Site]
        /// Set when the body has a shape that cannot be copied as-is.
        public let unsupported: String?
        /// True when running the body needs a compiler to resolve reified types.
        public let requiresReification: Bool
    }

    public init(classBytes: [UInt8], codeOffset: Int, codeSize: Int) {
        self.classBytes = classBytes
        self.codeOffset = codeOffset
        self.codeSize = codeSize
    }

    /// Parses the class's constant pool and this method's code.
    public func analyze(pool known: JVMRawConstantPool? = nil) throws -> Analysis {
        let pool: JVMRawConstantPool
        if let known {
            pool = known
        } else {
            guard classBytes.count > 10 else { throw JVMRawConstantPool.Invalid() }
            pool = try JVMRawConstantPool.parse(classBytes, at: 8).pool
        }
        let code = try JVMRawCode.parse(classBytes, at: codeOffset, size: codeSize, pool: pool)
        guard let scan = pool.scanReifiedBody(code.code),
              let status = ScanStatus(rawValue: scan.status),
              scan.sites.count.isMultiple(of: 5) else { throw JVMRawCode.Invalid() }

        let sites: [Site] = try stride(from: 0, to: scan.sites.count, by: 5).map { index in
            let words = scan.sites
            guard let identifier = pool.utf8(Int(words[index + 3])) else { throw JVMRawCode.Invalid() }
            return Site(
                start: Int(words[index]),
                end: Int(words[index + 1]),
                operation: Int(Int64(bitPattern: words[index + 2])),
                identifier: identifier,
                placeholderOpcode: UInt8(words[index + 4])
            )
        }
        return Analysis(
            pool: pool,
            code: code,
            sites: sites,
            unsupported: status.unsupported,
            requiresReification: status != .noReification
        )
    }

    private enum ScanStatus: UInt8 {
        case noReification = 0
        case supported = 1
        case invalidMarker = 2
        case classReification = 3
        case invokeDynamic = 4

        var unsupported: String? {
            switch self {
            case .noReification, .supported: nil
            case .invalidMarker: "an unrecognized reifiedOperationMarker call"
            case .classReification: "a lambda or object that needs class reification"
            case .invokeDynamic: "invokedynamic"
            }
        }
    }
}
