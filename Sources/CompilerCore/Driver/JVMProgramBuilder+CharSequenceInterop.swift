extension JVMProgramBuilder {
    func charSequenceInteropMethods(_ plan: JVMClassPlan, existing: [JVMFunction]) throws -> [JVMFunction] {
        guard !plan.methods.isEmpty || !plan.properties.isEmpty else { return [] }
        let methods = plan.methods.map(\.1)
        let properties = plan.properties.map { (name: $0.2.name, getter: $0.2.getter) }
        let forwarders = try JVMCharSequenceInteropPlan.forwarders(
            graph: charSequenceSupertypeGraph(root: plan.symbol),
            isInterface: plan.isInterface,
            methods: methods,
            properties: properties,
            existing: existing.map(\.reference)
        )

        func forward(_ target: JVMForeignMethod, as name: String) throws -> JVMFunction {
            let builder = try nominalBuilder(plan, name: name, parameters: target.parameters, result: target.result)
            let arguments = Array(builder.locals.dropFirst().prefix(target.parameters.count))
            let result = target.result == .unit ? nil : try builder.value(target.result)
            builder.instructions.append(.foreignCall(target, receiver: builder.thisValue!, arguments: arguments, result: result))
            builder.instructions.append(.returnValue(result))
            var function = builder.finish()
            function.access = 0x1001
            function.isSynthetic = true
            function.isMetadataHidden = true
            return function
        }

        return try forwarders.map { forwarder in
            let target = switch forwarder.bridge {
            case .charAt: methods[forwarder.targetIndex]
            case .length: properties[forwarder.targetIndex].getter
            }
            return try forward(target, as: forwarder.bridge.rawValue)
        }
    }

    private func charSequenceSupertypeGraph(root: SymbolID) -> [JVMCharSequenceInteropPlan.SupertypeNode] {
        var symbols = [root]
        var indices = [root: 0]
        var graph: [JVMCharSequenceInteropPlan.SupertypeNode] = []
        while graph.count < symbols.count {
            let symbol = symbols[graph.count]
            let parents = sema.symbols.directSupertypes(for: symbol).map { parent in
                if let index = indices[parent] { return index }
                let index = symbols.count
                indices[parent] = index
                symbols.append(parent)
                return index
            }
            graph.append(.init(isCharSequence: (try? className(symbol)) == "kotlin/CharSequence", parents: parents))
        }
        return graph
    }
}
