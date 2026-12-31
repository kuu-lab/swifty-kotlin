package enum JVMCharSequenceInteropPlan {
    package struct SupertypeNode {
        let isCharSequence: Bool
        let parents: [Int]

        package init(isCharSequence: Bool, parents: [Int]) {
            self.isCharSequence = isCharSequence
            self.parents = parents
        }
    }

    package enum Bridge: String, Equatable {
        case charAt, length
    }

    package struct Forwarder: Equatable {
        package let bridge: Bridge
        package let targetIndex: Int

        package init(bridge: Bridge, targetIndex: Int) {
            self.bridge = bridge
            self.targetIndex = targetIndex
        }
    }

    package static func forwarders(
        graph: [SupertypeNode],
        isInterface: Bool,
        methods: [JVMForeignMethod],
        properties: [(name: String, getter: JVMForeignMethod)],
        existing: [(name: String, descriptor: String)]
    ) throws -> [Forwarder] {
        // The payload ends with occupied signature IDs after the counted graph and candidate rows.
        var words: [UInt64] = [UInt64(graph.count), UInt64(methods.count), UInt64(properties.count)]
        for node in graph {
            words.append(node.isCharSequence ? 1 : 0)
            words.append(UInt64(node.parents.count))
            words.append(contentsOf: node.parents.map(UInt64.init))
        }

        var signatureIDs: [String: UInt64] = [:]
        func signatureID(_ key: String) -> UInt64 {
            if let id = signatureIDs[key] { return id }
            let id = UInt64(signatureIDs.count)
            signatureIDs[key] = id
            return id
        }

        func appendCandidate(_ target: JVMForeignMethod, nameMatches: Bool, bridge: Bridge) {
            let resultKind: UInt64
            switch target.result {
            case .int: resultKind = 1
            case .char: resultKind = 2
            default: resultKind = 0
            }
            words.append(contentsOf: [
                nameMatches ? 1 : 0,
                UInt64(target.parameters.count),
                target.parameters.first == .int ? 1 : 0,
                resultKind,
                target.isAbstract ? 1 : 0,
                signatureID(bridge.rawValue + target.descriptor),
            ])
        }
        for method in methods {
            appendCandidate(method, nameMatches: method.name == "get", bridge: .charAt)
        }
        for property in properties {
            appendCandidate(property.getter, nameMatches: property.name == "length", bridge: .length)
        }
        for reference in existing {
            words.append(signatureID(reference.name + reference.descriptor))
        }

        guard let result = LeanParser.runScan(JVMCharSequenceInteropInput(words: words, isInterface: isInterface)),
              result.valid,
              result.charAtPlusOne <= UInt64(methods.count),
              result.lengthPlusOne <= UInt64(properties.count)
        else {
            throw JVMFrontendError(message: "Lean JVM CharSequence interop planning failed.")
        }

        var forwarders: [Forwarder] = []
        if result.charAtPlusOne > 0 {
            forwarders.append(Forwarder(bridge: .charAt, targetIndex: Int(result.charAtPlusOne - 1)))
        }
        if result.lengthPlusOne > 0 {
            forwarders.append(Forwarder(bridge: .length, targetIndex: Int(result.lengthPlusOne - 1)))
        }
        return forwarders
    }
}
