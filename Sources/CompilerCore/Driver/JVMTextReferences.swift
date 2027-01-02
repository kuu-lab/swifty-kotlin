import CompilerJVMABI
import Foundation

private enum JVMTextReferenceTarget {
    case operation(JVMTextOperation)
    case facade(JVMForeignMethod, [ValueParamDecl])
    case regexExtension(JVMForeignMethod, [ValueParamDecl], member: JVMForeignMethod)
    case charIteratorNext(JVMForeignMethod)

    var parameters: [JVMTextParameter] {
        switch self {
        case let .operation(op): op.parameters
        case let .facade(method, _), let .regexExtension(method, _, _):
            method.parameters.dropFirst().enumerated().map { JVMTextParameter(name: "p\($0.offset)", type: $0.element) }
        case .charIteratorNext: []
        }
    }

    var defaultableDeclarations: [ValueParamDecl] {
        switch self {
        case let .facade(_, declarations), let .regexExtension(_, declarations, _): declarations
        case .operation, .charIteratorNext: []
        }
    }
}

extension JVMFunctionBuilder {
    private func verifiedRegexReferenceMember(_ entry: JVMTextLibraryMethod, symbol: SemanticSymbol) -> JVMForeignMethod? {
        let method = entry.method
        let sequence = JVMTextOperation.sequence
        let regex = JVMValueType.reference("kotlin/text/Regex", nullable: false)
        guard entry.adaptation == "regexExtension", let file = symbol.declSite?.start.file,
              context.jvmStdlibDeclarationFiles.contains(file),
              context.jvmTextLibraryBindings[file]?.legacyTextLibraryBinding == .regex,
              method.owner == "kotlin/text/StringsKt", method.isStatic, !method.isConstructor,
              !method.isSuspend, !method.isInterface, entry.extensionReceiver == sequence,
              method.parameters.count >= 2, method.parameters.count == entry.declarations.count + 1,
              method.parameters[0] == sequence, method.parameters[1] == regex,
              !entry.declarations.contains(where: \.isVararg) else { return nil }
        let defaults = entry.declarations.map(\.hasDefaultValue)
        // The existing adapter has exactly one default contract: a trailing
        // Int limit replaced by zero. Require the actual authored default on
        // both sides, rather than inferring its value from the descriptor.
        func hasZeroDefault(_ declarations: [ValueParamDecl]) -> Bool {
            guard let expression = declarations.last?.defaultValue,
                  case .intLiteral(0, _)? = arena.expr(expression) else { return false }
            return true
        }
        guard !defaults.dropLast().contains(true),
              defaults.last != true || (defaults.count > 1 && method.parameters.last == .int
                  && hasZeroDefault(entry.declarations))
        else { return nil }
        let shape = entry.method.regexExtensionMember
        let symbols = program.sema.symbols
        let fqName = ["kotlin", "text", "Regex", shape.name].map(context.interner.intern)
        func matchesPhysicalMember(_ member: JVMForeignMethod) -> Bool {
            member.owner == shape.owner && member.name == shape.name && member.descriptor == shape.descriptor
                && member.parameters.map(\.descriptor) == shape.parameters.map(\.descriptor)
                && member.result.descriptor == shape.result.descriptor
                && !member.isStatic && !member.isConstructor && !member.isSuspend && !member.isInterface
                && !member.isAbstract && !member.isProtected && !member.isPackagePrivate
        }
        let candidates = symbols.lookupAll(fqName: fqName).compactMap { candidate -> JVMForeignMethod? in
            guard symbols.symbol(candidate)?.declSite?.start.file == file,
                  let member = program.textLibraryMethods[candidate], member.adaptation == nil,
                  member.extensionReceiver == nil, matchesPhysicalMember(member.method),
                  !member.declarations.contains(where: \.isVararg),
                  member.declarations.map(\.hasDefaultValue) == [false] + Array(defaults.dropFirst()),
                  defaults.last != true || hasZeroDefault(member.declarations)
            else { return nil }
            if let imports = context.jvmImports, imports.hasClassFile(shape.owner) {
                // Imported member carriers can include platform/nullability
                // facts absent from the source adapter's logical signature.
                // Validate the actual bound physical ABI, then use the same
                // canonical carrier shape as the direct adapter.
                guard let physical = imports.method(for: candidate), matchesPhysicalMember(physical)
                else { return nil }
            } else {
                guard member.method.parameters == shape.parameters, member.method.result == shape.result
                else { return nil }
            }
            return shape
        }
        return candidates.count == 1 ? candidates[0] : nil
    }


    private func isExactPackedVarargReference(_ id: ExprID, entry: JVMTextLibraryMethod, unbound: Bool) throws -> Bool {
        // A callable reference supplying the declared array is a regular ABI
        // call, not scalar-vararg packing or any other callable adaptation.
        let binding = program.sema.bindings.callableReferenceBinding(for: id)
        guard entry.adaptation == nil,
              binding?.isCallableReferenceAdapter != true, binding?.hidesKCallable != true,
              binding?.boundContextParameterTypes.isEmpty != false,
              let function = functionType(id), !function.isSuspend, function.contextReceivers.isEmpty,
              entry.extensionReceiver != nil,
              entry.method.parameters.count == entry.declarations.count + 1 else { return false }

        let inputs = [function.receiver].compactMap { $0 } + function.params
        let receiverCount = unbound ? 1 : 0
        guard inputs.count == entry.declarations.count + receiverCount else { return false }
        if unbound, try program.type(inputs[0]) != entry.method.parameters[0] { return false }
        for (index, input) in inputs.dropFirst(receiverCount).enumerated() {
            let physical = entry.method.parameters[index + 1]
            guard (binding?.parameterMapping[index] ?? index) == index,
                  !entry.declarations[index].isVararg || physical.descriptor.hasPrefix("["),
                  try program.type(input) == physical else { return false }
        }
        return try program.type(function.returnType) == entry.method.result
    }

    private func textReferenceTarget(_ id: ExprID, symbol: SymbolID, signature: FunctionSignature, unbound: Bool) throws -> JVMTextReferenceTarget? {
        guard program.methods[symbol] == nil, context.jvmImports?.method(for: symbol) == nil, program.references[symbol] == nil,
              !signature.isSuspend, let semanticReceiver = signature.receiverType,
              let declared = program.sema.symbols.symbol(symbol) else { return nil }
        var publicInlineFacade: String?
        if program.inlineDeclarations[symbol] != nil {
            guard declared.visibility == .public, program.textLibraryMethods[symbol] != nil,
                  let file = declared.declSite?.start.file,
                  context.sourceManager.origin(of: file) == .residualStdlib
            else { return nil }
            guard let declaration = context.jvmTextLibraryBindings[file],
                  declaration.publicInlineFacadeReferences,
                  let facade = declaration.runtimeFacade else { return nil }
            publicInlineFacade = facade
        }
        if let entry = program.textLibraryMethods[symbol] {
            let method = entry.method
            // An explicitly catalogued public inline facade carries an ABI
            // invocation contract independent of the text-operation planner.
            // Invoke the static facade directly; KCallable.call on a JVM
            // multifile part can fail even when the facade method is public.
            // Keep adapted, suspend, context and vararg shapes on their existing
            // paths and retain FunctionReferenceImpl reflection metadata.
            if method.owner == publicInlineFacade, entry.adaptation == nil,
               entry.extensionReceiver != nil, method.isStatic, !method.isConstructor,
               !method.isSuspend, !entry.declarations.contains(where: \.isVararg),
               method.name == context.interner.resolve(declared.name),
               let binding = program.sema.bindings.callableReferenceBinding(for: id),
               !binding.isCallableReferenceAdapter, binding.boundContextParameterTypes.isEmpty,
               let function = functionType(id), function.contextReceivers.isEmpty, !function.isSuspend,
               method.parameters.count == entry.declarations.count + 1,
               ([function.receiver].compactMap { $0 } + function.params).count
                   == entry.declarations.count + (unbound ? 1 : 0),
               entry.declarations.indices.allSatisfy({ (binding.parameterMapping[$0] ?? $0) == $0 }),
               try program.type(function.returnType) != .unit || method.result == .unit {
                return .facade(method, entry.declarations)
            }
            let requiresVarargAdaptation = try entry.declarations.contains(where: \.isVararg)
                && !isExactPackedVarargReference(id, entry: entry, unbound: unbound)
            let regexMember = verifiedRegexReferenceMember(entry, symbol: declared)
            let facts = LeanTextReferenceTargetPlanner.LibraryFacts(
                adaptation: entry.adaptation == nil ? 0 : (entry.adaptation == "charIteratorNext" ? 1 : (regexMember == nil ? 2 : 3)),
                hasExtensionReceiver: entry.extensionReceiver != nil,
                methodIsStatic: method.isStatic,
                methodIsConstructor: method.isConstructor,
                methodIsSuspend: method.isSuspend,
                owner: method.owner,
                name: method.name,
                anyVarargDeclarations: requiresVarargAdaptation
            )
            let query = LeanTextReferenceTargetPlanner.Query(
                isTextOperationEligible: false, receiverReferenceName: nil, receiverIsNullable: false,
                functionName: "", parameterDescriptors: []
            )
            switch LeanTextReferenceTargetPlanner.authoritativeSelect(library: facts, query: query) {
            case .charIteratorNext: return .charIteratorNext(method)
            case .facade: return .facade(method, entry.declarations)
            case .regexExtension:
                return regexMember.map { .regexExtension(method, entry.declarations, member: $0) }
            case .none, .operation: return nil
            }
        }
        // Input preparation keeps the original ordering: the declaration-site
        // gate runs before any type resolution, so foreign receivers never
        // resolve types (or note their function arities) on this path.
        guard let site = declared.declSite else { return nil }
        let isTextOperationEligible = context.jvmTextOperationFallbackFiles.contains(site.start.file)
        guard isTextOperationEligible else { return nil }
        let receiver = try program.type(semanticReceiver)
        let parameterTypes = try signature.parameterTypes.map(program.type)
        let query = LeanTextReferenceTargetPlanner.Query(
            isTextOperationEligible: isTextOperationEligible,
            receiverReferenceName: receiver.referenceName,
            receiverIsNullable: receiver.isNullable,
            functionName: context.interner.resolve(declared.name),
            parameterDescriptors: parameterTypes.map(\.descriptor)
        )
        switch LeanTextReferenceTargetPlanner.authoritativeSelect(library: nil, query: query) {
        case .operation(let index): return .operation(JVMTextOperation.operations[index])
        case .none, .charIteratorNext, .facade, .regexExtension: return nil
        }
    }

    func textReference(_ id: ExprID, symbol: SymbolID, receiver: ExprID?, unbound: Bool) throws -> JVMValue? {
        guard let signature = program.sema.symbols.functionSignature(for: symbol),
              let target = try textReferenceTarget(id, symbol: symbol, signature: signature, unbound: unbound) else { return nil }
        let binding = program.sema.bindings.callableReferenceBinding(for: id)
        guard let function = functionType(id), function.contextReceivers.isEmpty,
              binding?.boundContextParameterTypes.isEmpty != false else {
            throw fail("Unsupported JVM text callable reference shape.", id)
        }
        let bound = unbound ? nil : try receiver.map(requireValue) ?? implicitExtensionReceiver(id)
        guard unbound || bound != nil else { throw fail("Missing JVM text callable reference receiver.", id) }
        let captures = [bound].compactMap { $0 }
        let inputTypes = try ([function.receiver].compactMap { $0 } + function.params).map(program.type)
        let resultType = try program.type(function.returnType)
        let receiverType = try program.type(signature.receiverType!)
        let number = program.nextClosure; program.nextClosure += 1
        let container = owner?.name ?? program.facadeName, name = container + "$Reference" + String(number)
        let helperRef = JVMFunctionReference(name: "$textReference" + String(number), parameters: captures.map(\.type) + inputTypes, result: resultType, owner: container, ownerIsInterface: owner?.isInterface == true)
        let helper = JVMFunctionBuilder(program: program, declaration: FunDecl(range: arena.exprRange(id)!, name: context.interner.intern(helperRef.name), modifiers: [], body: .unit), reference: helperRef, owner: owner)
        helper.isStaticBody = true; helper.isSuspendBody = function.isSuspend
        let inputs = try helperRef.parameters.map { try helper.value($0) }
        var arguments = Array(inputs.dropFirst(captures.count))
        guard bound != nil || !arguments.isEmpty else { throw fail("Missing JVM text callable reference receiver.", id) }
        let source = try helper.convert(bound == nil ? arguments.removeFirst() : inputs[0], to: receiverType)
        let parameters = target.parameters
        var supplied: [Int: [JVMValue]] = [:]
        for (index, argument) in arguments.enumerated() { supplied[binding?.parameterMapping[index] ?? index, default: []].append(argument) }
        guard supplied.keys.allSatisfy(parameters.indices.contains) else { throw fail("Invalid JVM text callable reference argument mapping.", id) }
        var values: [JVMValue] = []
        var varargConversion = false
        var masks = Array(repeating: UInt32(0), count: (parameters.count + 31) / 32)
        for (index, parameter) in parameters.enumerated() {
            let provided = supplied[index] ?? []
            if parameter.variadic {
                let array = JVMValueType.reference("[" + parameter.type.descriptor, nullable: false)
                if provided.count == 1, provided[0].type.descriptor == array.descriptor { values.append(provided[0]) }
                else {
                    varargConversion = true
                    values.append(try helper.textVararg(provided.map { ($0, false) }, element: parameter.type))
                }
            } else if provided.count == 1 {
                values.append(try helper.convert(provided[0], to: parameter.type))
            } else if provided.isEmpty {
                let declarations = target.defaultableDeclarations
                if declarations.indices.contains(index), declarations[index].hasDefaultValue {
                    masks[index / 32] |= UInt32(1) << UInt32(index % 32)
                    values.append(try helper.zero(parameter.type))
                } else { values.append(try helper.textFallback(parameter, source: source, id: id)) }
            } else { throw fail("Invalid JVM text callable reference argument mapping.", id) }
        }
        let returned: JVMValue?
        let physicalResult: JVMValueType
        let sourceOwner: String, signatureName: String?, sourceDescriptor: String
        let parameterTypes = parameters.map { $0.variadic ? JVMValueType.reference("[" + $0.type.descriptor, nullable: false) : $0.type }
        switch target {
        case let .operation(op):
            returned = try helper.emitTextOperation(op, source: source, values: values)
            physicalResult = try program.type(signature.returnType)
            let isJDKStringIntern = op.name == "intern" && op.owner == "java/lang/String" && op.instance
            // JVM stubs narrow some CharSequence extensions to String (`String.isBlank`).
            // Recording the stub's receiver breaks `KFunction.call`, which looks the
            // method up by this descriptor; kotlinc records the real declaration.
            let realReceiver = !op.instance && op.method == nil && op.owner == "kotlin/text/StringsKt"
                && op.receiverType.descriptor != receiverType.descriptor && op.result.descriptor == physicalResult.descriptor
            sourceOwner = isJDKStringIntern ? op.owner : "kotlin/text/StringsKt"
            signatureName = isJDKStringIntern ? (op.method ?? op.name) : nil
            let sourceParameters = isJDKStringIntern ? parameterTypes : [realReceiver ? op.receiverType : receiverType] + parameterTypes
            sourceDescriptor = "(" + sourceParameters.map(\.descriptor).joined() + ")" + physicalResult.descriptor
        case let .facade(method, _):
            physicalResult = method.result
            sourceOwner = method.owner
            signatureName = method.name
            sourceDescriptor = method.descriptor
            let output = method.result == .unit ? nil : try helper.value(method.result)
            var arguments = [try helper.convert(source, to: method.parameters[0])] + values
            var target = method
            if masks.contains(where: { $0 != 0 }) {
                arguments += try helper.maskArguments(masks, constructor: false)
                let types = method.parameters + Array(repeating: JVMValueType.int, count: masks.count) + [.reference("java/lang/Object", nullable: true)]
                target = JVMForeignMethod(owner: method.owner, name: method.name + "$default", descriptor: "(" + types.map(\.descriptor).joined() + ")" + method.result.descriptor, parameters: types, result: method.result, isStatic: true, isInterface: false, isAbstract: false)
            }
            helper.instructions.append(.foreignCall(target, receiver: nil, arguments: arguments, result: output))
            returned = output
        case let .regexExtension(method, _, member):
            physicalResult = method.result
            sourceOwner = method.owner
            signatureName = method.name
            sourceDescriptor = method.descriptor
            returned = try helper.emitRegexExtension(member: member, source: source, values: values,
                usesDefault: masks.contains(where: { $0 != 0 }), resolved: nil)
        case let .charIteratorNext(method):
            physicalResult = method.result
            sourceOwner = "kotlin/collections/CharIterator"
            signatureName = "next"
            sourceDescriptor = "()Ljava/lang/Character;"
            let output = try helper.value(method.result)
            helper.instructions.append(.foreignCall(method, receiver: source, arguments: [], result: output))
            returned = output
        }
        helper.instructions.append(.returnValue(resultType == .unit ? nil : try returned.map { try helper.convert($0, to: resultType) }))
        program.syntheticFunctions[container, default: []].append(helper.finish())
        let unitConversion = resultType == .unit && physicalResult != .unit
        let adapted = binding?.isCallableReferenceAdapter == true || unitConversion || function.isSuspend
            || parameters.count != signature.parameterTypes.count
        var generated = try program.closureClass(name, captures: captures.enumerated().map { ("capture\($0.offset)", $0.element.type) }, inputs: inputTypes, result: resultType, helper: helperRef, suspend: function.isSuspend, superclass: "kotlin/jvm/internal/" + (adapted ? "AdaptedFunctionReference" : "FunctionReferenceImpl"))
        let arity = inputTypes.count + (function.isSuspend ? 1 : 0)
        guard arity <= 22 else { throw fail("JVM callable reference arity exceeds 22.", id) }
        program.functionArities.insert(arity)
        var flags: Int32 = 1
        if case .charIteratorNext = target { flags = 0 }
        if adapted, varargConversion { flags |= 2 }
        if function.isSuspend { flags |= 4 }
        if unitConversion { flags |= 8 }
        let sourceName = context.interner.resolve(program.sema.symbols.symbol(symbol)!.name)
        try initializeReferenceSuperclass(&generated, arity: arity, bound: bound, sourceOwner: sourceOwner, sourceName: sourceName, signatureName: signatureName, sourceDescriptor: sourceDescriptor, flags: flags)
        program.closureClasses.append(generated)
        return try constructJDK(name, parameters: captures.map(\.type), arguments: captures)
    }
}

// The JVM registry is immutable. Encode its scalar selection facts once, lazily,
// while keeping the original candidate indices tied to JVMTextOperation.operations.
extension LeanTextReferenceTargetPlanner {
    private static let jvmOperations = makeOperationTable(
        JVMTextOperation.operations,
        name: \.name,
        receiver: \.receiver,
        parameters: \.parameters,
        descriptor: { $0.type.descriptor },
        variadic: \.variadic,
        hasFallback: { $0.fallback != nil }
    )

    static func authoritativeSelect(library: LibraryFacts?, query: Query) -> Decision {
        authoritativeSelect(library: library, query: query, operations: jvmOperations)
    }
}
