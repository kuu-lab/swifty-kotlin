enum LeanJVMCollectionDelegation {
    struct Candidate {
        let target: JVMForeignMethod
        let isMutable: Bool
        let isMutating: Bool
        let isReadOnlyOnly: Bool

        // Mirrors Candidate.decode in the Lean word binding.
        var flags: UInt64 {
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

    enum Action: UInt64 {
        case unsupported = 1
        case forward = 2
        case arrayHelper = 3
        case typedArrayHelper = 4
    }

    static func actions(existing: [JVMFunctionReference], candidates: [Candidate]) -> [Action?] {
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
            tag == 0 ? nil : requireLeanResult(Action(rawValue: tag))
        }
    }
}
