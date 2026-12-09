struct ProjectedReceiverVariancePolicy: Sendable {
    enum Owner: String, CaseIterable {
        case list = "List"
        case set = "Set"
        case collection = "Collection"
        case sequence = "Sequence"
        case map = "Map"
        case mutableMap = "MutableMap"

        init?(memberFQName: [InternedString], knownNames: KnownCompilerNames) {
            guard memberFQName.count == 4, memberFQName[0] == knownNames.kotlin else { return nil }
            switch (memberFQName[1], memberFQName[2]) {
            case (knownNames.collections, knownNames.list): self = .list
            case (knownNames.collections, knownNames.set): self = .set
            case (knownNames.collections, knownNames.collection): self = .collection
            case (knownNames.kotlinSequencesPackage[1], knownNames.sequence): self = .sequence
            case (knownNames.collections, knownNames.map): self = .map
            case (knownNames.collections, knownNames.mutableMap): self = .mutableMap
            default: return nil
            }
        }
    }

    struct Rule: Sendable {
        let signatureMask: UInt8

        func allows(_ candidate: SymbolID, symbols: SymbolTable) -> Bool {
            // Bits represent arities 1 and 2, with the InlineOnly bit second in each pair.
            // Bit 4 covers a missing signature or any other arity.
            if signatureMask == 0b1_1111 { return true }
            guard let arity = symbols.functionSignature(for: candidate)?.parameterTypes.count,
                  arity == 1 || arity == 2
            else {
                return signatureMask & 0b1_0000 != 0
            }
            let inlineOnly = symbols.annotations(for: candidate).contains {
                KnownCompilerAnnotation.inlineOnly.matches($0.annotationFQName)
            }
            let shift = 2 * (arity - 1) + (inlineOnly ? 1 : 0)
            return (signatureMask >> shift) & 1 != 0
        }
    }

    let externalLinks: Set<String>
    let memberRules: [Owner: [StringInternerKey: Rule]]

    init?(serialized: String) {
        // The first row lists link names. Each remaining row contains an owner, a decimal mask, and members.
        let rows = serialized.split(separator: "\n")
        guard let links = rows.first, rows.count == Owner.allCases.count + 1 else { return nil }

        var memberRules: [Owner: [StringInternerKey: Rule]] = [:]
        for row in rows.dropFirst() {
            let fields = row.split(separator: " ")
            guard fields.count >= 3, let owner = Owner(rawValue: String(fields[0])),
                  memberRules[owner] == nil, let mask = UInt8(fields[1]), mask <= 0b1_1111
            else {
                return nil
            }
            var rules: [StringInternerKey: Rule] = [:]
            for name in fields.dropFirst(2) {
                rules[StringInternerKey(String(name))] = Rule(signatureMask: mask)
            }
            memberRules[owner] = rules
        }
        self.externalLinks = Set(links.split(separator: " ").map(String.init))
        self.memberRules = memberRules
    }
}
