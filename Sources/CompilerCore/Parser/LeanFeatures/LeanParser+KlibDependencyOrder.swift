extension LeanParser {
    private typealias ComputeKlibDependencyOrder = @convention(c) (
        UnsafePointer<UInt>, Int, UInt, UInt, UInt8, UnsafeMutablePointer<UInt>, Int
    ) -> Int

    private static let klibDependencyOrderEntry = featureSymbol(
        "kswiftk_lean_parser_klib_dependency_order", as: ComputeKlibDependencyOrder.self
    )

    static func klibDependencyOrder(
        _ modules: [DataFlowSemaPhase.KlibModule],
        stdlibPresent: Bool,
        reportMissing: (String, String) -> Void
    ) -> [DataFlowSemaPhase.KlibModule]? {
        guard !modules.isEmpty else { return [] }
        guard let compute = klibDependencyOrderEntry else { return nil }

        var nameIDs: [String: UInt] = [:]
        func nameID(_ name: String) -> UInt {
            if let id = nameIDs[name] { return id }
            let id = UInt(nameIDs.count)
            nameIDs[name] = id
            return id
        }

        let empty = nameID("")
        let stdlib = nameID("stdlib")
        var words: [UInt] = []
        var edges: [(module: Int, name: String)] = []
        for (index, module) in modules.enumerated() {
            words.append(nameID(module.uniqueName))
            words.append(UInt(module.manifest.depends.count))
            for dependency in module.manifest.depends {
                words.append(nameID(dependency))
                edges.append((index, dependency))
            }
        }

        var result = [UInt](repeating: 0, count: modules.count + edges.count)
        let written = words.withUnsafeBufferPointer { input in
            result.withUnsafeMutableBufferPointer { output in
                compute(input.baseAddress!, input.count, empty, stdlib, stdlibPresent ? 1 : 0,
                        output.baseAddress!, output.count)
            }
        }
        guard written > 0, written <= result.count else { return nil }

        var ordered: [DataFlowSemaPhase.KlibModule] = []
        let moduleCount = UInt(modules.count)
        for node in result.prefix(written) {
            if node < moduleCount {
                ordered.append(modules[Int(node)])
            } else {
                let index = node - moduleCount
                guard index < UInt(edges.count) else { return nil }
                let edge = edges[Int(index)]
                reportMissing(modules[edge.module].uniqueName, edge.name)
            }
        }
        return ordered
    }
}
