package enum JVMDataObjectMethod: CaseIterable {
    case equals, hashCode, toString

    package var signature: (name: String, parameters: [JVMValueType], result: JVMValueType) {
        switch self {
        case .equals:
            ("equals", [.reference("java/lang/Object", nullable: true)], .boolean)
        case .hashCode:
            ("hashCode", [], .int)
        case .toString:
            ("toString", [], .string)
        }
    }

    private var wireIndex: Int {
        switch self {
        case .equals: 0
        case .hashCode: 1
        case .toString: 2
        }
    }

    private static let bySignature = Dictionary(uniqueKeysWithValues: allCases.map { method in
        let ref = method.signature
        let descriptor = "(" + ref.parameters.map(\.descriptor).joined() + ")" + ref.result.descriptor
        return (ref.name + descriptor, method)
    })

    package struct Declaration {
        let method: JVMDataObjectMethod
        let isFinal: Bool
    }

    package struct Node {
        let declarations: [Declaration]
        let parents: [Int]

        package init(declarations: [Declaration], parents: [Int]) {
            self.declarations = declarations
            self.parents = parents
        }
    }

    package static func declaration(_ name: String, _ descriptor: String, isFinal: Bool) -> Declaration? {
        guard let method = bySignature[name + descriptor] else { return nil }
        return Declaration(method: method, isFinal: isFinal)
    }

    package static func synthesisPlan(nodes: [Node]) -> [Self] {
        var words: [UInt64] = [UInt64(nodes.count)]
        for node in nodes {
            words.append(UInt64(node.declarations.count))
            words.append(contentsOf: node.declarations.map {
                UInt64($0.method.wireIndex * 2 + ($0.isFinal ? 1 : 0))
            })
            words.append(UInt64(node.parents.count))
            words.append(contentsOf: node.parents.map(UInt64.init))
        }
        let result = requireLeanResult(LeanParser.runScan(JVMDataObjectSynthesisInput(values: words)))
        precondition(result.valid && result.mask < 8, "Invalid Lean JVM data object synthesis plan.")
        return allCases.filter { result.mask & (1 << $0.wireIndex) != 0 }
    }
}
