import Foundation

private extension JVMDataObjectMethod {
    func emit(in program: JVMProgramBuilder, for plan: JVMClassPlan) throws -> JVMFunction {
        let ref = signature
        let builder = try program.nominalBuilder(plan, name: ref.name, parameters: ref.parameters, result: ref.result)
        let returned: JVMValue
        switch self {
        case .equals:
            returned = try builder.value(.boolean)
            builder.instructions.append(.instanceOf(builder.locals[1], plan.name, returned))
        case .hashCode:
            let sourceName = program.sema.symbols.symbol(plan.symbol)!.fqName.map(program.context.interner.resolve).joined(separator: ".")
            returned = try builder.constant(.int(JVMNameHash.javaStringHash(sourceName)), .int)
        case .toString:
            returned = try builder.constant(.string(program.context.interner.resolve(plan.object!.name)), .string)
        }
        builder.instructions.append(.returnValue(returned))
        var function = builder.finish()
        function.access = 1
        function.isPrivate = false
        return function
    }
}

extension JVMProgramBuilder {
    func dataObjectMethods(_ plan: JVMClassPlan, existing: [JVMFunction]) throws -> [JVMFunction] {
        var symbols = [plan.symbol]
        var indices = [plan.symbol: 0]
        var nodes: [JVMDataObjectMethod.Node] = []
        var index = 0
        while index < symbols.count {
            let symbol = symbols[index]
            let declarations: [JVMDataObjectMethod.Declaration]
            if symbol == plan.symbol {
                declarations = existing.compactMap { method in
                    JVMDataObjectMethod.declaration(method.reference.name, method.reference.descriptor, isFinal: true)
                }
            } else if let source = classes[symbol] {
                declarations = source.methods.compactMap { declaration, method in
                    guard !method.isStatic, !method.isSuspend, !declaration.modifiers.contains(.private) else { return nil }
                    return JVMDataObjectMethod.declaration(
                        method.name, method.descriptor, isFinal: !source.isInterface && memberFinal(declaration.modifiers)
                    )
                }
            } else if let binary = try? className(symbol), let imported = context.jvmImports?.classes[binary] {
                declarations = (imported.methods + imported.bridgeMethods).compactMap { method in
                    guard !method.isStatic else { return nil }
                    return JVMDataObjectMethod.declaration(method.name, method.descriptor, isFinal: method.isFinal)
                }
            } else {
                declarations = []
            }

            let parents = sema.symbols.directSupertypes(for: symbol)
            var parentIndices: [Int] = []
            for parent in parents {
                let parentIndex = indices[parent, default: symbols.count]
                if parentIndex == symbols.count {
                    indices[parent] = parentIndex
                    symbols.append(parent)
                }
                parentIndices.append(parentIndex)
            }
            nodes.append(.init(declarations: declarations, parents: parentIndices))
            index += 1
        }

        return try JVMDataObjectMethod.synthesisPlan(nodes: nodes).map { method in
            try method.emit(in: self, for: plan)
        }
    }
}
