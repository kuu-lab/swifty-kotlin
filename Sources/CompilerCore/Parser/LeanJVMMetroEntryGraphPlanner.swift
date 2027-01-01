import CompilerJVMABI

/// Owns ordered Metro interface traversal, wire IDs and selected method recovery.
/// Source and imported declaration discovery remain caller-owned.
package enum LeanJVMMetroEntryGraphPlanner {
    package enum Outcome {
        case success([CompilerJVMABI.JVMForeignMethod])
        case invalid(CompilerJVMABI.JVMForeignMethod)
    }

    package static func select(
        graph: String,
        memberKey: (CompilerJVMABI.JVMForeignMethod) -> String,
        loadOwner: (String) throws -> (interfaces: [String], methods: [CompilerJVMABI.JVMForeignMethod])?
    ) throws -> Outcome {
        var ownerOrder = [graph]
        var ownerIndexes = [graph: 0]
        var ownerInputs: [(interfaces: [UInt64], methods: [(id: UInt64, key: String, isAbstract: Bool, isSuspend: Bool, parameterCount: UInt64, isUnit: Bool)])] = []
        var flatMethods: [CompilerJVMABI.JVMForeignMethod] = []
        var scanIndex = 0

        while scanIndex < ownerOrder.count {
            let owner = ownerOrder[scanIndex]
            scanIndex += 1
            guard let (interfaceNames, declared) = try loadOwner(owner) else {
                ownerInputs.append((interfaces: [], methods: []))
                continue
            }

            let interfaces = interfaceNames.map { name -> UInt64 in
                if let existing = ownerIndexes[name] { return UInt64(existing) }
                let index = ownerOrder.count
                ownerIndexes[name] = index
                ownerOrder.append(name)
                return UInt64(index)
            }
            var methods: [(id: UInt64, key: String, isAbstract: Bool, isSuspend: Bool, parameterCount: UInt64, isUnit: Bool)] = []
            for method in declared {
                let id = flatMethods.count
                flatMethods.append(method)
                methods.append((
                    id: UInt64(id),
                    key: memberKey(method),
                    isAbstract: method.isAbstract,
                    isSuspend: method.isSuspend,
                    parameterCount: UInt64(method.parameters.count),
                    isUnit: method.result == .unit
                ))
            }
            ownerInputs.append((interfaces: interfaces, methods: methods))
        }

        switch requireLeanResult(LeanParser.metroEntrySelection(owners: ownerInputs)) {
        case .invalid(let id):
            return .invalid(flatMethods[id])
        case .success(let ids):
            return .success(ids.map { flatMethods[$0] })
        }
    }
}
