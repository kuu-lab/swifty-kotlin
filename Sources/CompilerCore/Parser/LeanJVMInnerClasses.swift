package struct LeanJVMInnerClasses {
    package enum Failure: Error {
        case unavailable
    }

    private var ids: [String: UInt64] = [:]
    private var rows: [UInt64: [(index: UInt64, outer: UInt64)]] = [:]
    private var children: [UInt64: [UInt64]] = [:]
    private let emittedCount: UInt64
    private let entryCount: Int

    package init(emitted: [String], entries: [(name: String, outer: String?)]) {
        var names: [String: UInt64] = [:]
        func id(_ name: String) -> UInt64 {
            if let existing = names[name] { return existing }
            let next = UInt64(names.count + 1)
            names[name] = next
            return next
        }
        for name in emitted { _ = id(name) }
        emittedCount = UInt64(names.count)
        entryCount = entries.count
        for (index, entry) in entries.enumerated() {
            let name = id(entry.name)
            let outer = entry.outer.map(id) ?? 0
            rows[name, default: []].append((UInt64(index), outer))
            if outer != 0 { children[outer, default: []].append(name) }
        }
        ids = names
    }

    package func relevant(owner: String, root: String, references: Set<String>) throws -> [Int] {
        let ownerID = ids[owner] ?? 0
        let rootID = ids[root] ?? 0
        let nested = children[ownerID] ?? []
        var words = references.compactMap { ids[$0] }
        let referenceCount = UInt64(words.count)
        words.append(contentsOf: nested)
        var requested = Set(words)
        if ownerID != 0 { requested.insert(ownerID) }
        var sent: Set<UInt64> = []
        while true {
            for name in requested {
                guard sent.insert(name).inserted else { throw Failure.unavailable }
                let group = rows[name] ?? []
                words.append(name)
                words.append(UInt64(group.count))
                for row in group {
                    words.append(row.index)
                    words.append(row.outer)
                }
            }
            let input = JVMInnerClassesInput(
                words: words, referenceCount: referenceCount, childCount: UInt64(nested.count),
                owner: ownerID, root: rootID, emittedCount: emittedCount
            )
            guard let result = LeanParser.runScan(input) else { throw Failure.unavailable }
            switch result.status {
            case .malformed:
                throw Failure.unavailable
            case .needsRows:
                guard !result.indices.isEmpty,
                      result.indices.allSatisfy({ $0 > 0 && $0 <= UInt64(ids.count) })
                else { throw Failure.unavailable }
                requested = Set(result.indices)
            case .selected:
                return try result.indices.map {
                    guard $0 < UInt64(entryCount) else { throw Failure.unavailable }
                    return Int($0)
                }
            }
        }
    }
}
