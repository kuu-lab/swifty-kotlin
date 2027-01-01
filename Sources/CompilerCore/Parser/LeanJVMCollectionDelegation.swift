package enum LeanJVMCollectionDelegation {
    package struct Candidate {
        package let target: JVMForeignMethod
        let isMutable: Bool
        let isMutating: Bool
        let isReadOnlyOnly: Bool

        package init(target: JVMForeignMethod, isMutable: Bool, isMutating: Bool, isReadOnlyOnly: Bool) {
            self.target = target
            self.isMutable = isMutable
            self.isMutating = isMutating
            self.isReadOnlyOnly = isReadOnlyOnly
        }

        // Mirrors Candidate.decode in the Lean word binding.
        fileprivate var flags: UInt64 {
            var flags: UInt64 = 0
            if isMutable { flags |= 1 }
            if isMutating { flags |= 2 }
            if isReadOnlyOnly { flags |= 4 }
            if target.owner == "java/util/Map" { flags |= 8 }
            if target.name == "getOrDefault" { flags |= 16 }
            if target.name == "toArray" { flags |= 32 }
            if !target.parameters.isEmpty { flags |= 64 }
            return flags
        }
    }

    package enum Action: Equatable {
        case unsupported, forward, arrayHelper, typedArrayHelper
    }

    private static func action(forWireCode code: UInt64) -> Action? {
        switch code {
        case 1: .unsupported
        case 2: .forward
        case 3: .arrayHelper
        case 4: .typedArrayHelper
        default: nil
        }
    }

    package static func actions(existing: [(name: String, descriptor: String)], candidates: [Candidate]) -> [Action?] {
        guard !candidates.isEmpty else { return [] }
        var signatureIDs: [String: UInt64] = [:]
        func signatureID(_ name: String, _ descriptor: String) -> UInt64 {
            let signature = name + descriptor
            if let id = signatureIDs[signature] { return id }
            let id = UInt64(signatureIDs.count)
            signatureIDs[signature] = id
            return id
        }
        var words = existing.map { signatureID($0.name, $0.descriptor) }
        words.reserveCapacity(existing.count + 2 * candidates.count)
        for candidate in candidates {
            words.append(signatureID(candidate.target.name, candidate.target.descriptor))
            words.append(candidate.flags)
        }
        let input = JVMCollectionDelegationInput(words: words, existingCount: UInt64(existing.count))
        let result = requireLeanResult(LeanParser.runScan(input))
        precondition(result.actions.count == candidates.count, "Invalid Lean collection delegation plan size")
        return result.actions.map { tag in
            tag == 0 ? nil : requireLeanResult(action(forWireCode: tag))
        }
    }
}
