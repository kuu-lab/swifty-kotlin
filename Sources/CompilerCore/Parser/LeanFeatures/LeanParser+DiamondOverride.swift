enum LeanDiamondOverride {
    struct InterfaceProvider {
        let implementationID: SymbolID
        let directInterfaceID: SymbolID
        let ownerInterfaceID: SymbolID
        let inheritanceDepth: Int
        let isConcrete: Bool
        let isOverride: Bool
    }

    struct Bucket {
        let superclassMembers: [SymbolID]
        let coveredInterfaces: Set<SymbolID>
        let providers: [InterfaceProvider]
    }

    struct Conflict: Equatable {
        enum Kind: UInt64 {
            case superclass = 1
            case interfaces = 2
        }

        let kind: Kind
        let providerIDs: [SymbolID]
    }

    private static let entryPoint = LeanParser.featureSymbol(
        "kswiftk_lean_batch_diamond_override", as: LeanBatchCall.EntryPoint.self
    )

    static func decide(
        buckets: [Bucket], inheritedInterfaces: [SymbolID: Set<SymbolID>]
    ) -> [Conflict?] {
        guard !buckets.isEmpty else { return [] }
        var input = [UInt64(buckets.count), UInt64(inheritedInterfaces.count)]

        func appendIDs(_ ids: some Collection<SymbolID>) {
            input.append(UInt64(ids.count))
            input.append(contentsOf: ids.map(encode))
        }

        for (owner, inherited) in inheritedInterfaces {
            input.append(encode(owner))
            appendIDs(inherited)
        }

        var outputCapacity = 0
        for bucket in buckets {
            appendIDs(bucket.superclassMembers)
            appendIDs(bucket.coveredInterfaces)
            input.append(UInt64(bucket.providers.count))
            for provider in bucket.providers {
                input.append(encode(provider.implementationID))
                input.append(encode(provider.directInterfaceID))
                input.append(encode(provider.ownerInterfaceID))
                input.append(UInt64(provider.inheritanceDepth))
                let flags: UInt64 = (provider.isConcrete ? 1 : 0) | (provider.isOverride ? 2 : 0)
                input.append(flags)
            }
            outputCapacity += 2 + bucket.superclassMembers.count + bucket.providers.count
        }

        let output = LeanBatchCall.invoke(entryPoint, input: input, outputCapacity: outputCapacity)
        let words = requireLeanResult(try? output.get())
        return requireLeanResult(decode(words, bucketCount: buckets.count))
    }

    private static func encode(_ id: SymbolID) -> UInt64 {
        // Preserve Int32 ordering when Lean sorts interface IDs as naturals.
        UInt64(UInt32(bitPattern: id.rawValue) ^ 0x8000_0000)
    }

    private static func decode(
        _ output: [UInt64], bucketCount: Int
    ) -> [Conflict?]? {
        var conflicts: [Conflict?] = []
        var index = 0
        for _ in 0 ..< bucketCount {
            guard output.count - index >= 2,
                  let count = Int(exactly: output[index + 1]),
                  count <= output.count - index - 2
            else { return nil }
            let kind = output[index]
            index += 2
            if kind == 0 {
                guard count == 0 else { return nil }
                conflicts.append(nil)
                continue
            }
            guard let conflictKind = Conflict.Kind(rawValue: kind), count > 0 else { return nil }
            var ids: [SymbolID] = []
            ids.reserveCapacity(count)
            for word in output[index ..< index + count] {
                guard let encoded = UInt32(exactly: word) else { return nil }
                ids.append(SymbolID(rawValue: Int32(bitPattern: encoded ^ 0x8000_0000)))
            }
            conflicts.append(Conflict(kind: conflictKind, providerIDs: ids))
            index += count
        }
        return index == output.count ? conflicts : nil
    }
}
