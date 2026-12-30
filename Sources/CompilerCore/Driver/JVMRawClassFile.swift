public import CompilerJVMABI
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
        guard bytes.indices.contains(start),
              let scan = LeanParser.runScan(
                  JVMConstantPoolScanInput(bytes: bytes, start: UInt64(start)),
                  capacityBoost: min((bytes.count - start) / 3, Int(UInt16.max))
              ),
              let end = Int(exactly: scan.endOffset),
              end <= bytes.count, start <= end - 2 else { throw Invalid() }

        var pool = JVMRawConstantPool()
        pool.entries.reserveCapacity(scan.sizes.count + 1)
        pool.reifiedScanEntries.reserveCapacity(scan.sizes.count + 1)
        var prefixes: [UInt64] = [0]
        prefixes.reserveCapacity(scan.sizes.count + 1)
        var offset = start + 2
        for size in scan.sizes {
            guard size <= UInt64(end - offset) else { throw Invalid() }
            let next = offset + Int(size)
            let entry = bytes[offset..<next]
            pool.entries.append(Data(entry))
            if size == 0 {
                pool.reifiedScanEntries.append(0)
                prefixes.append(0)
            } else {
                pool.reifiedScanEntries.append(Self.reifiedScanEntry(entry, tag: bytes[offset]))
                // The Lean input keeps the tag in bits 32–39, followed by the first four bytes.
                var prefix: UInt64 = 0
                for (position, byte) in bytes[offset..<offset + min(Int(size), 5)].enumerated() {
                    prefix |= UInt64(byte) << ((4 - position) * 8)
                }
                prefixes.append(prefix)
            }
            offset = next
        }
        guard offset == end else { throw Invalid() }
        if prefixes.count > 1 {
            let plan = requireLeanResult(LeanParser.runScan(JVMRawConstantPoolPlanInput(prefixes: prefixes)))
            precondition(plan.references.count == prefixes.count)
            pool.referencePlan = plan
        }
        return (pool, end)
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

// Lean-backed decoding remains in CompilerCore.
extension JVMRawCode {
    /// Parses the attribute payload that starts at `offset` (after the attribute header).
    static func parse(_ bytes: [UInt8], at start: Int, size: Int, pool: JVMRawConstantPool) throws -> JVMRawCode {
        guard let layout = LeanJVMRawClassfile.scanJVMRawCode(
            bytes, at: start, size: size,
            matchesStackMapName: { pool.utf8($0) == "StackMapTable" }
        ) else { throw Invalid() }
        return JVMRawCode(
            maxStack: layout.maxStack, maxLocals: layout.maxLocals, code: Array(bytes[layout.code]),
            exceptions: layout.exceptions, stackMapTable: layout.stackMap.map { Data(bytes[$0]) }
        )
    }
}

extension JVMReifiedBody {
    public struct Analysis: Sendable {
        public let pool: JVMRawConstantPool
        public let code: JVMRawCode
        public let sites: [Site]
        /// Set when the body has a shape that cannot be copied as-is.
        public let unsupported: String?
        /// True when running the body needs a compiler to resolve reified types.
        public let requiresReification: Bool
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
