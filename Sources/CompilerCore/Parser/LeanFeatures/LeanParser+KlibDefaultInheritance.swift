extension LeanParser {
    struct KlibDefaultNode {
        let arity: Int?
        let flagCount: Int
        let hasDefault: Bool
        let knownOwner: Int?
        let bases: [Int]
    }

    private static let klibDefaultInheritance = featureSymbol(
        "kswiftk_lean_batch_klib_default_inheritance", as: LeanBatchCall.EntryPoint.self
    )

    static func klibDefaultOwners(nodes: [KlibDefaultNode], roots: [Int]) -> [Int?] {
        var input: [UInt64] = [UInt64(nodes.count), UInt64(roots.count)]
        input.append(contentsOf: roots.map(UInt64.init))
        for node in nodes {
            input.append(node.arity.map(UInt64.init) ?? .max)
            input.append(UInt64(node.flagCount))
            input.append(node.hasDefault ? 1 : 0)
            input.append(node.knownOwner.map(UInt64.init) ?? .max)
            input.append(UInt64(node.bases.count))
            input.append(contentsOf: node.bases.map(UInt64.init))
        }
        let output = requireLeanResult(try? LeanBatchCall.invoke(
            klibDefaultInheritance, input: input, outputCapacity: roots.count
        ).get())
        precondition(output.count == roots.count)
        return output.map { word in
            guard word != .max else { return nil }
            precondition(word < UInt64(nodes.count))
            return Int(word)
        }
    }
}
