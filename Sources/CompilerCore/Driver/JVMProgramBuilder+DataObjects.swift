import Foundation

private enum JVMDataObjectMethod: Int, CaseIterable {
    case equals, hashCode, toString

    private var reference: JVMFunctionReference {
        switch self {
        case .equals:
            JVMFunctionReference(name: "equals", parameters: [.reference("java/lang/Object", nullable: true)], result: .boolean)
        case .hashCode:
            JVMFunctionReference(name: "hashCode", parameters: [], result: .int)
        case .toString:
            JVMFunctionReference(name: "toString", parameters: [], result: .string)
        }
    }

    private static let bySignature = Dictionary(uniqueKeysWithValues: allCases.map { method in
        let reference = method.reference
        return (reference.name + reference.descriptor, method)
    })

    static func declaration(_ name: String, _ descriptor: String, isFinal: Bool) -> UInt64? {
        guard let method = bySignature[name + descriptor] else { return nil }
        return UInt64(method.rawValue * 2 + (isFinal ? 1 : 0))
    }

    func emit(in program: JVMProgramBuilder, for plan: JVMClassPlan) throws -> JVMFunction {
        let ref = reference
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
        var words: [UInt64] = [0]
        var index = 0
        while index < symbols.count {
            let symbol = symbols[index]
            let declarations: [UInt64]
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
            words.append(UInt64(declarations.count))
            words.append(contentsOf: declarations)
            words.append(UInt64(parents.count))
            for parent in parents {
                let parentIndex = indices[parent, default: symbols.count]
                if parentIndex == symbols.count {
                    indices[parent] = parentIndex
                    symbols.append(parent)
                }
                words.append(UInt64(parentIndex))
            }
            index += 1
        }
        words[0] = UInt64(symbols.count)

        let result = requireLeanResult(LeanParser.runScan(JVMDataObjectSynthesisInput(values: words)))
        precondition(result.valid && result.mask < 8, "Invalid Lean JVM data object synthesis plan.")
        return try JVMDataObjectMethod.allCases.compactMap { method in
            guard result.mask & (1 << method.rawValue) != 0 else { return nil }
            return try method.emit(in: self, for: plan)
        }
    }
}
