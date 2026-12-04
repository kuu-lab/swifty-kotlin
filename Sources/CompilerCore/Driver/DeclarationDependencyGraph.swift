import Foundation

/// Per-declaration hashes used to decide what a source change invalidates.
///
/// * `signatureHash` covers everything callers can observe (name, parameter and
///   return types, modifiers, type parameters, and — for `inline` declarations —
///   the body, because inlining copies it into callers).
/// * `bodyHash` covers the implementation only.
///
/// The hashes are produced by the front end from syntax, never from `SymbolID`
/// or arena indices, so they are stable across runs.
public struct DeclarationUnit: Equatable, Codable, Sendable {
    public let id: String
    public let signatureHash: String
    public let bodyHash: String
    public let references: Set<String>

    public init(id: String, signatureHash: String, bodyHash: String, references: Set<String>) {
        self.id = id
        self.signatureHash = signatureHash
        self.bodyHash = bodyHash
        self.references = references
    }
}

public struct DeclarationDependencyGraph: Equatable, Codable, Sendable {
    public private(set) var units: [String: DeclarationUnit]

    public init(units: [DeclarationUnit] = []) {
        var map: [String: DeclarationUnit] = [:]
        for unit in units { map[unit.id] = unit }
        self.units = map
    }

    /// Declarations that must be recompiled when going from `previous` to `self`.
    ///
    /// * new or body-only changes invalidate just that declaration;
    /// * a signature change (or removal) additionally invalidates its direct
    ///   dependents. Further propagation is not needed: dependents' own
    ///   signature hashes are recomputed from the new sources, so if a
    ///   dependent's observable signature changed it appears here itself and
    ///   brings its own dependents along.
    /// * references that cannot be resolved to a known declaration are ignored.
    public func invalidated(since previous: DeclarationDependencyGraph) -> Set<String> {
        if let leanResult = leanInvalidated(since: previous) {
            return leanResult
        }
        return legacyInvalidated(since: previous)
    }

    func legacyInvalidated(since previous: DeclarationDependencyGraph) -> Set<String> {
        var dependents: [String: Set<String>] = [:]
        for unit in units.values {
            for reference in unit.references { dependents[reference, default: []].insert(unit.id) }
        }
        // A dependent's *previous* references also matter: a declaration that
        // used to call a removed function must be rebuilt (and now fail Sema).
        var previousDependents: [String: Set<String>] = [:]
        for unit in previous.units.values {
            for reference in unit.references { previousDependents[reference, default: []].insert(unit.id) }
        }

        var result = Set<String>()
        for (id, unit) in units {
            guard let old = previous.units[id] else {
                result.insert(id)
                continue
            }
            if old.bodyHash != unit.bodyHash || old.references != unit.references {
                result.insert(id)
            }
            if old.signatureHash != unit.signatureHash {
                result.insert(id)
                result.formUnion(dependents[id] ?? [])
                result.formUnion(previousDependents[id] ?? [])
            }
        }
        for id in previous.units.keys where units[id] == nil {
            result.formUnion(previousDependents[id] ?? [])
        }
        return result.filter { units[$0] != nil }
    }

    private func leanInvalidated(since previous: DeclarationDependencyGraph) -> Set<String>? {
        var declarationNames = Set(units.keys).union(previous.units.keys)
        for unit in units.values { declarationNames.formUnion(unit.references) }
        for unit in previous.units.values { declarationNames.formUnion(unit.references) }
        let orderedDeclarationNames = declarationNames.sorted()
        var declarationIDs: [String: Int] = [:]
        for (index, name) in orderedDeclarationNames.enumerated() {
            declarationIDs[name] = index
        }

        var hashNames = Set<String>()
        for unit in units.values {
            hashNames.insert(unit.signatureHash)
            hashNames.insert(unit.bodyHash)
        }
        for unit in previous.units.values {
            hashNames.insert(unit.signatureHash)
            hashNames.insert(unit.bodyHash)
        }
        var hashIDs: [String: Int] = [:]
        for (index, name) in hashNames.sorted().enumerated() {
            hashIDs[name] = index
        }

        func appendUnits(_ graphUnits: [String: DeclarationUnit], to input: inout [UInt64]) {
            for name in orderedDeclarationNames {
                guard let unit = graphUnits[name], let id = declarationIDs[name],
                      let signatureHash = hashIDs[unit.signatureHash],
                      let bodyHash = hashIDs[unit.bodyHash]
                else { continue }
                let references = unit.references.sorted().compactMap { declarationIDs[$0] }
                guard references.count == unit.references.count else { continue }
                input.append(UInt64(id))
                input.append(UInt64(signatureHash))
                input.append(UInt64(bodyHash))
                input.append(UInt64(references.count))
                input.append(contentsOf: references.map { UInt64($0) })
            }
        }

        var input: [UInt64] = [
            UInt64(orderedDeclarationNames.count), UInt64(hashIDs.count),
            UInt64(units.count), UInt64(previous.units.count),
        ]
        appendUnits(units, to: &input)
        appendUnits(previous.units, to: &input)

        guard let invalidatedIDs = LeanParser.declarationInvalidation(input, outputCapacity: units.count) else {
            return nil
        }
        var result = Set<String>()
        for id in invalidatedIDs {
            guard orderedDeclarationNames.indices.contains(id) else { return nil }
            result.insert(orderedDeclarationNames[id])
        }
        return result
    }

    public func cacheKey(for id: String, environment: String) -> String? {
        guard let unit = units[id] else { return nil }
        var parts = ["decl-v1", environment, unit.id, unit.signatureHash, unit.bodyHash]
        for reference in unit.references.sorted() {
            parts.append("\(reference)=\(units[reference]?.signatureHash ?? "external")")
        }
        return ContentAddressedStore.makeKey(parts: parts)
    }
}
