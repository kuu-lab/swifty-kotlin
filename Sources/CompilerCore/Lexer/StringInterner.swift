import Foundation

struct StringInternerKey: Hashable {
    let string: String

    init(_ string: String) {
        self.string = string
    }

    static func == (lhs: StringInternerKey, rhs: StringInternerKey) -> Bool {
        let sameBytes = lhs.string.utf8.withContiguousStorageIfAvailable { left in
            rhs.string.utf8.withContiguousStorageIfAvailable { right in
                left.count == right.count
                    && (left.count == 0 || memcmp(left.baseAddress!, right.baseAddress!, left.count) == 0)
            }
        }
        return (sameBytes ?? nil) ?? lhs.string.utf16.elementsEqual(rhs.string.utf16)
    }

    func hash(into hasher: inout Hasher) {
        var contiguous = string
        contiguous.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
        hasher.combine(UInt8(0xFF))
    }
}

public final class StringInterner: @unchecked Sendable {
    private var nextID: Int32 = 0
    // Swift String hashing uses canonical equivalence. Kotlin string literals
    // and identifiers must remain distinct when their UTF-16 sequences differ.
    private var map: [StringInternerKey: Int32] = [:]
    private var values: [String] = []
    private let lock = NSLock()
    private let compilerNamesLock = NSLock()
    private var compilerNames: KnownCompilerNames?
    private let builtinTypeNamesLock = NSLock()
    private var builtinTypeNames: BuiltinTypeNames?
    private let boxingCalleesLock = NSLock()
    private var boxingCallees: BoxingCalleeTable?

    public init() {}

    /// Preserves AST name IDs without allowing worker-local utility names to
    /// perturb the module's interning order. Escaping names must be remapped
    /// by replaying the declaration's ordered string delta at join.
    func makeSemaWorkerInterner() -> StringInterner {
        makeWorkerInterner()
    }

    /// The caller must remap any worker-created strings before publishing
    /// them into the module namespace.
    func makeWorkerInterner() -> StringInterner {
        compilerNamesLock.lock()
        let existingCompilerNames = compilerNames
        compilerNamesLock.unlock()
        builtinTypeNamesLock.lock()
        let existingBuiltinTypeNames = builtinTypeNames
        builtinTypeNamesLock.unlock()
        boxingCalleesLock.lock()
        let existingBoxingCallees = boxingCallees
        boxingCalleesLock.unlock()
        lock.lock()
        defer { lock.unlock() }
        let worker = StringInterner()
        worker.nextID = nextID
        worker.map = map
        worker.values = values
        worker.compilerNames = existingCompilerNames
        worker.builtinTypeNames = existingBuiltinTypeNames
        worker.boxingCallees = existingBoxingCallees
        return worker
    }

    /// Keep compiler-name IDs local to this interner. Use a separate lock
    /// because creation calls intern().
    func cachedCompilerNames(create: () -> KnownCompilerNames) -> KnownCompilerNames {
        compilerNamesLock.lock()
        defer { compilerNamesLock.unlock() }
        if let compilerNames {
            return compilerNames
        }
        let names = create()
        compilerNames = names
        return names
    }

    /// Keeps the IDs local to this interner; separate lock because creation
    /// calls intern().
    func cachedBuiltinTypeNames(create: () -> BuiltinTypeNames) -> BuiltinTypeNames {
        builtinTypeNamesLock.lock()
        defer { builtinTypeNamesLock.unlock() }
        if let builtinTypeNames {
            return builtinTypeNames
        }
        let names = create()
        builtinTypeNames = names
        return names
    }

    /// The immutable boxing table contains only IDs from this interner.
    /// Its first use retains the original interning order; worker snapshots
    /// may share a previously created table because they copy the same IDs.
    func cachedBoxingCallees(create: () -> BoxingCalleeTable) -> BoxingCalleeTable {
        boxingCalleesLock.lock()
        defer { boxingCalleesLock.unlock() }
        if let boxingCallees { return boxingCallees }
        let table = create()
        boxingCallees = table
        return table
    }

    public func intern(_ string: String) -> InternedString {
        lock.lock()
        defer { lock.unlock() }
        let key = StringInternerKey(string)
        if let existing = map[key] {
            return InternedString(rawValue: existing)
        }
        let id = nextID
        nextID += 1
        map[key] = id
        values.append(string)
        return InternedString(rawValue: id)
    }

    func internQualifiedName(_ string: String) -> [InternedString] {
        lock.lock()
        defer { lock.unlock() }
        return string.split(separator: ".").map { component in
            let value = String(component)
            let key = StringInternerKey(value)
            if let existing = map[key] {
                return InternedString(rawValue: existing)
            }
            let id = nextID
            nextID += 1
            map[key] = id
            values.append(value)
            return InternedString(rawValue: id)
        }
    }

    public func resolve(_ id: InternedString) -> String {
        lock.lock()
        defer { lock.unlock() }
        let index = Int(id.rawValue)
        guard index >= 0, index < values.count else {
            return ""
        }
        return values[index]
    }

    public func snapshotValues() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }

    var internedStringCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return values.count
    }

    func workerStrings(since count: Int) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return Array(values.dropFirst(count))
    }

    func mergeWorkerStrings(_ strings: [String], startingAt count: Int) -> [InternedString: InternedString] {
        var mapping: [InternedString: InternedString] = [:]
        for (offset, string) in strings.enumerated() {
            mapping[InternedString(rawValue: Int32(count + offset))] = intern(string)
        }
        return mapping
    }

    public func preload(_ strings: [String]) {
        for string in strings {
            _ = intern(string)
        }
    }
}
