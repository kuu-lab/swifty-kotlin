import Foundation

/// A method's `Code` attribute, with the parts needed to clone it.
public struct JVMRawCode: Sendable {
    public var maxStack: UInt16
    public var maxLocals: UInt16
    public var code: [UInt8]
    public var exceptions: [(start: UInt16, end: UInt16, handler: UInt16, type: UInt16)]
    public var stackMapTable: Data?

    package struct Invalid: Error {
        package init() {}
    }

    package init(
        maxStack: UInt16, maxLocals: UInt16, code: [UInt8],
        exceptions: [(start: UInt16, end: UInt16, handler: UInt16, type: UInt16)],
        stackMapTable: Data? = nil
    ) {
        self.maxStack = maxStack
        self.maxLocals = maxLocals
        self.code = code
        self.exceptions = exceptions
        self.stackMapTable = stackMapTable
    }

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

        package init(start: Int, end: Int, operation: Int, identifier: String, placeholderOpcode: UInt8) {
            self.start = start
            self.end = end
            self.operation = operation
            self.identifier = identifier
            self.placeholderOpcode = placeholderOpcode
        }
    }

    public init(classBytes: [UInt8], codeOffset: Int, codeSize: Int) {
        self.classBytes = classBytes
        self.codeOffset = codeOffset
        self.codeSize = codeSize
    }

}

/// A copy of a classpath method body with its `reifiedOperationMarker`
/// sequences replaced by operations on concrete types. The copy keeps the
/// source class's constant pool indices, so only the patched sequences differ.
public struct JVMReifiedClone: Sendable {
    public enum Operation: Sendable {
        case anewarray(String)
        case checkcast(String)
        /// Fails on null with `message` before casting, like a Kotlin `as` to a non-null type.
        case checkcastNotNull(String, message: String)
        case instanceOf(String)
        case ldcClass(String)
        /// Calls a static helper in the clone's class, then optionally casts the result.
        case helperCall(name: String, descriptor: String, checkcast: String?)
    }

    public struct Patch: Sendable {
        /// The marker's first instruction and the end of its placeholder instruction.
        public let start: Int
        public let end: Int
        public let operation: Operation

        public init(start: Int, end: Int, operation: Operation) {
            self.start = start
            self.end = end
            self.operation = operation
        }
    }

    public let name: String
    public let descriptor: String
    public let body: JVMReifiedBody
    public let patches: [Patch]

    public init(name: String, descriptor: String, body: JVMReifiedBody, patches: [Patch]) {
        self.name = name
        self.descriptor = descriptor
        self.body = body
        self.patches = patches
    }
}
