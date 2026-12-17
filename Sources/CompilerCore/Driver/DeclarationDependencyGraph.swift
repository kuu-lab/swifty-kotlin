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
        return requireLeanResult(leanInvalidated(since: previous))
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
        // ASCII is ordered in Lean. Only Swift knows its exact Unicode comparison
        // semantics; supply that order for mixed sets without changing spelling.
        let references = unit.references.allSatisfy { $0.utf8.allSatisfy { $0 < 128 } }
            ? Array(unit.references) : unit.references.sorted()
        var bytes: [UInt8] = []
        func appendCount(_ count: Int) {
            withUnsafeBytes(of: UInt64(count).littleEndian) { bytes.append(contentsOf: $0) }
        }
        func appendText(_ text: String) {
            appendCount(text.utf8.count)
            bytes.append(contentsOf: text.utf8)
        }

        appendCount(4 + 2 * references.count)
        appendText(environment)
        appendText(unit.id)
        appendText(unit.signatureHash)
        appendText(unit.bodyHash)
        for name in references {
            appendText(name)
            let signature = units[name]?.signatureHash
            appendCount(1 + (signature?.utf8.count ?? 0))
            bytes.append(signature == nil ? 0 : 1)
            if let signature { bytes.append(contentsOf: signature.utf8) }
        }
        // Input packs eight bytes per word; output uses a word per byte.
        // Each dependency replaces 17 framing bytes with at most 20 length
        // bytes, an equals sign and the eight-byte external marker.
        let result = requireLeanResult(LeanParser.runScan(
            DeclarationCacheKeyInput(bytes: bytes), capacityBoost: bytes.count + 12 * references.count
        ))
        guard !result.words.isEmpty else { return nil }
        return FileFingerprint.sha256Hex(Data(result.words.map { UInt8($0) }))
    }
}
