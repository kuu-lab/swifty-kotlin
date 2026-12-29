import Foundation

struct PrecomputedBundledMemberIndex: Sendable {
    private struct Entry: Sendable {
        let ownerComponents: Range<Int>
        let ownerComponentCount: Int
        let name: Range<Int>
        let arity: Int
    }

    private static let magic = Array("KKMI".utf8)
    // v1 could contain fabricated List→Iterable ownership rows. The record
    // layout is unchanged, but accepting that inventory as declaration-only
    // evidence would restore the retired migration bridge.
    static let version: UInt32 = 2
    private static let headerSize = 12
    private static let maximumEntryCount = 2_000_000
    private static let maximumFieldSize = 16 * 1024 * 1024

    private let data: Data
    private let entries: [Entry]
    private let interner: StringInterner

    static func entryCount(in data: Data, totalByteCount: UInt64) -> UInt32? {
        guard data.count >= Self.headerSize,
              Array(data[0 ..< 4]) == Self.magic,
              Self.readUInt32(data, at: 4) == Self.version,
              let rawCount = Self.readUInt32(data, at: 8),
              rawCount <= UInt32(Self.maximumEntryCount),
              totalByteCount >= UInt64(Self.headerSize) + UInt64(rawCount) * 12,
              rawCount != 0 || totalByteCount == UInt64(Self.headerSize)
        else {
            return nil
        }
        return rawCount
    }

    init?(data: Data, interner: StringInterner) {
        guard let rawCount = Self.entryCount(in: data, totalByteCount: UInt64(data.count)) else { return nil }

        var cursor = Self.headerSize
        var decodedEntries: [Entry] = []
        decodedEntries.reserveCapacity(Int(rawCount))
        var previous: Entry?

        for _ in 0 ..< rawCount {
            guard let ownerCount = Self.readUInt32(data, at: cursor), ownerCount <= 1024 else {
                return nil
            }
            cursor += 4

            let ownerComponentsStart = cursor
            for _ in 0 ..< ownerCount {
                guard Self.readStringRange(data, cursor: &cursor) != nil else { return nil }
            }
            let ownerComponents = ownerComponentsStart ..< cursor
            guard let name = Self.readStringRange(data, cursor: &cursor),
                  let rawArity = Self.readUInt32(data, at: cursor)
            else {
                return nil
            }
            cursor += 4

            let entry = Entry(
                ownerComponents: ownerComponents,
                ownerComponentCount: Int(ownerCount),
                name: name,
                arity: Int(rawArity)
            )
            if let previous, Self.compare(previous, entry, data: data) != .orderedAscending {
                return nil
            }
            decodedEntries.append(entry)
            previous = entry
        }

        guard cursor == data.count else { return nil }
        self.data = data
        entries = decodedEntries
        self.interner = interner
    }

    func contains(owner: [InternedString], name: InternedString, arity: Int) -> Bool {
        contains(owner: owner, name: name, arity: Optional(arity))
    }

    func contains(owner: [InternedString], name: InternedString) -> Bool {
        contains(owner: owner, name: name, arity: nil)
    }

    private func contains(owner: [InternedString], name: InternedString, arity: Int?) -> Bool {
        let ownerBytes = owner.map { Array(interner.resolve($0).utf8) }
        let nameBytes = Array(interner.resolve(name).utf8)
        var lower = 0
        var upper = entries.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if Self.compare(
                entries[middle],
                owner: ownerBytes,
                name: nameBytes,
                arity: arity,
                data: data
            ) == .orderedAscending {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        guard lower < entries.count else { return false }
        return Self.compare(
            entries[lower],
            owner: ownerBytes,
            name: nameBytes,
            arity: arity,
            data: data
        ) == .orderedSame
    }

    private struct EncodedKey {
        let owner: [[UInt8]]
        let name: [UInt8]
        let arity: Int
    }

    static func encode(keys: Set<BundledMemberKey>, interner: StringInterner) -> Data {
        // Resolve each distinct ID once when possible. IDs preserve exact UTF-16
        // spellings; String equality would collapse canonically equivalent names.
        // Arrays share storage between encoded keys until mutated (they are not).
        // Bound the local memo for libraries with many unique member names.
        var utf8ByID: [InternedString: [UInt8]] = [:]
        func encodedBytes(_ id: InternedString) -> [UInt8] {
            if let bytes = utf8ByID[id] { return bytes }
            let bytes = Array(interner.resolve(id).utf8)
            if !bytes.isEmpty, utf8ByID.count < 4096 {
                utf8ByID[id] = bytes
            }
            return bytes
        }
        // The existing sort and wire order still compare exact UTF-8 bytes.
        let sortedKeys = keys.map { key in
            EncodedKey(
                owner: key.ownerFQName.map(encodedBytes),
                name: encodedBytes(key.name),
                arity: key.arity
            )
        }.sorted { lhs, rhs in
            let ownerOrder = compareOwnerBytes(lhs.owner, rhs.owner)
            if ownerOrder != .orderedSame { return ownerOrder == .orderedAscending }
            let nameOrder = compareUTF8(lhs.name, rhs.name)
            if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
            return lhs.arity < rhs.arity
        }

        var result = Data(Self.magic)
        appendUInt32(Self.version, to: &result)
        appendUInt32(UInt32(clamping: sortedKeys.count), to: &result)
        for key in sortedKeys {
            appendUInt32(UInt32(clamping: key.owner.count), to: &result)
            for component in key.owner {
                appendBytes(component, to: &result)
            }
            appendBytes(key.name, to: &result)
            appendUInt32(UInt32(clamping: key.arity), to: &result)
        }
        return result
    }

    private static func compare(
        _ lhs: Entry,
        _ rhs: Entry,
        data: Data
    ) -> ComparisonResult {
        let sharedOwnerCount = min(lhs.ownerComponentCount, rhs.ownerComponentCount)
        var lhsCursor = lhs.ownerComponents.lowerBound
        var rhsCursor = rhs.ownerComponents.lowerBound
        for _ in 0 ..< sharedOwnerCount {
            let lhsComponent = readStringRange(data, cursor: &lhsCursor)!
            let rhsComponent = readStringRange(data, cursor: &rhsCursor)!
            let order = compare(lhsComponent, rhsComponent, data: data)
            if order != .orderedSame { return order }
        }
        if lhs.ownerComponentCount != rhs.ownerComponentCount {
            return lhs.ownerComponentCount < rhs.ownerComponentCount ? .orderedAscending : .orderedDescending
        }
        let nameOrder = compare(lhs.name, rhs.name, data: data)
        if nameOrder != .orderedSame { return nameOrder }
        if lhs.arity == rhs.arity { return .orderedSame }
        return lhs.arity < rhs.arity ? .orderedAscending : .orderedDescending
    }

    private static func compare(
        _ entry: Entry,
        owner: [[UInt8]],
        name: [UInt8],
        arity: Int?,
        data: Data
    ) -> ComparisonResult {
        let sharedOwnerCount = min(entry.ownerComponentCount, owner.count)
        var cursor = entry.ownerComponents.lowerBound
        for index in 0 ..< sharedOwnerCount {
            let component = readStringRange(data, cursor: &cursor)!
            let order = compare(component, to: owner[index], data: data)
            if order != .orderedSame { return order }
        }
        if entry.ownerComponentCount != owner.count {
            return entry.ownerComponentCount < owner.count ? .orderedAscending : .orderedDescending
        }
        let nameOrder = compare(entry.name, to: name, data: data)
        if nameOrder != .orderedSame { return nameOrder }
        guard let arity else { return .orderedSame }
        if entry.arity == arity { return .orderedSame }
        return entry.arity < arity ? .orderedAscending : .orderedDescending
    }

    private static func compare(_ lhs: Range<Int>, _ rhs: Range<Int>, data: Data) -> ComparisonResult {
        let sharedCount = min(lhs.count, rhs.count)
        for offset in 0 ..< sharedCount {
            let leftByte = data[lhs.lowerBound + offset]
            let rightByte = data[rhs.lowerBound + offset]
            if leftByte != rightByte {
                return leftByte < rightByte ? .orderedAscending : .orderedDescending
            }
        }
        if lhs.count == rhs.count { return .orderedSame }
        return lhs.count < rhs.count ? .orderedAscending : .orderedDescending
    }

    private static func compare(_ lhs: Range<Int>, to rhs: [UInt8], data: Data) -> ComparisonResult {
        let sharedCount = min(lhs.count, rhs.count)
        for offset in 0 ..< sharedCount {
            let leftByte = data[lhs.lowerBound + offset]
            let rightByte = rhs[offset]
            if leftByte != rightByte {
                return leftByte < rightByte ? .orderedAscending : .orderedDescending
            }
        }
        if lhs.count == rhs.count { return .orderedSame }
        return lhs.count < rhs.count ? .orderedAscending : .orderedDescending
    }

    private static func compareOwnerBytes(_ lhs: [[UInt8]], _ rhs: [[UInt8]]) -> ComparisonResult {
        let sharedCount = min(lhs.count, rhs.count)
        for index in 0 ..< sharedCount {
            let order = compareUTF8(lhs[index], rhs[index])
            if order != .orderedSame { return order }
        }
        if lhs.count == rhs.count { return .orderedSame }
        return lhs.count < rhs.count ? .orderedAscending : .orderedDescending
    }

    private static func compareUTF8(_ left: [UInt8], _ right: [UInt8]) -> ComparisonResult {
        let sharedCount = min(left.count, right.count)
        for index in 0 ..< sharedCount where left[index] != right[index] {
            return left[index] < right[index] ? .orderedAscending : .orderedDescending
        }
        if left.count == right.count { return .orderedSame }
        return left.count < right.count ? .orderedAscending : .orderedDescending
    }

    private static func readStringRange(_ data: Data, cursor: inout Int) -> Range<Int>? {
        guard let rawLength = readUInt32(data, at: cursor),
              rawLength <= UInt32(maximumFieldSize)
        else {
            return nil
        }
        cursor += 4
        let length = Int(rawLength)
        guard cursor <= data.count, length <= data.count - cursor else { return nil }
        let range = cursor ..< cursor + length
        cursor += length
        return range
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32? {
        guard offset >= 0, offset <= data.count - 4 else { return nil }
        return UInt32(data[offset])
            | UInt32(data[offset + 1]) << 8
            | UInt32(data[offset + 2]) << 16
            | UInt32(data[offset + 3]) << 24
    }

    private static func appendBytes(_ bytes: [UInt8], to data: inout Data) {
        appendUInt32(UInt32(clamping: bytes.count), to: &data)
        data.append(contentsOf: bytes)
    }

    private static func appendUInt32(_ value: UInt32, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }
}
