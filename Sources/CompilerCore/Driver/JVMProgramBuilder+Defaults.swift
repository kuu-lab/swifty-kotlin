import Foundation

struct JVMDefaultMethodLayout {
    let parameters: [JVMValueType]
    let receiverIndex: Int?
    let originalIndices: Range<Int>
    let maskIndices: Range<Int>

    init?(receiver: JVMValueType?, original: [JVMValueType], valueParameterCount: Int, isSuspend: Bool = false) {
        let plan = requireLeanResult(LeanParser.runWordBatch([JVMDefaultMethodLayoutInput(
            parameterCount: UInt64(original.count),
            parameterSlots: UInt64(original.reduce(0) { $0 + $1.width }),
            valueParameterCount: UInt64(valueParameterCount),
            hasReceiver: receiver != nil,
            hasContinuation: isSuspend
        )])?.first)
        guard plan.valid else { return nil }

        originalIndices = Int(plan.parameterStart)..<Int(plan.maskStart)
        maskIndices = Int(plan.maskStart)..<Int(plan.markerIndex)
        receiverIndex = receiver.map { _ in Int(plan.parameterStart) - 1 }

        var parameters = original
        if let receiver, let receiverIndex { parameters.insert(receiver, at: receiverIndex) }
        parameters.insert(contentsOf: repeatElement(.int, count: maskIndices.count), at: maskIndices.lowerBound)
        parameters.insert(.reference("java/lang/Object", nullable: true), at: maskIndices.upperBound)
        self.parameters = parameters
    }
}

extension JVMProgramBuilder {
    func defaultOwner(_ symbol: SymbolID) -> SymbolID {
        var current = symbol, seen: Set<SymbolID> = []
        while seen.insert(current).inserted {
            if let forwarded = sema.symbols.classDelegationForwardingMethodInfo(for: current) { current = forwarded.interfaceMethodSymbol; continue }
            if sourceParameters[current]?.contains(where: \.hasDefaultValue) == true { return current }
            guard let parent = sema.symbols.overrideDefaultsBaseSymbol(for: current) else { return current }
            current = parent
        }
        return current
    }

    func defaultReference(_ symbol: SymbolID) throws -> JVMFunctionReference {
        let method = methods[symbol] ?? context.jvmImports?.methods[symbol]
        let ref = references[symbol]
        // Imported ordinary interface defaults must have a real physical
        // helper. Do not synthesize a modern owner when only the legacy ABI
        // exists, or when the helper is missing from the supplied classpath.
        if ref == nil, let imported = context.jvmImports?.method(for: symbol),
           imported.isInterface, !imported.isStatic, !imported.isSuspend,
           imported.kotlinSuspendFunction == nil, imported.kotlinComposeABI == nil,
           context.jvmImports?.isExtension(symbol) != true,
           let signature = sema.symbols.functionSignature(for: symbol),
           signature.contextParameterTypes.isEmpty,
           let site = sema.symbols.symbol(symbol)?.declSite,
           context.sourceManager.jvmProvenance(of: site.start.file) == .importedClassfile {
            guard let helper = context.jvmImports?.importedDefaultMethods[symbol] else {
                throw JVMFrontendError(message: "Missing physical JVM interface default method.")
            }
            return JVMFunctionReference(name: helper.name, parameters: helper.parameters, result: helper.result,
                                        owner: helper.owner, ownerIsInterface: helper.isInterface)
        }
        let valueParameterCount = sourceParameters[symbol]?.count ?? sema.symbols.functionSignature(for: symbol)?.parameterTypes.count
        guard let valueParameterCount, ref != nil || method != nil else { throw JVMFrontendError(message: "Missing JVM default declaration.") }
        let dispatch = method.flatMap { $0.isStatic ? nil : JVMValueType.reference($0.owner, nullable: false) }
        let isSuspend = ref?.isSuspend ?? method?.isSuspend ?? false
        guard let layout = JVMDefaultMethodLayout(receiver: dispatch, original: ref?.parameters ?? method!.parameters,
                                                  valueParameterCount: valueParameterCount, isSuspend: isSuspend)
        else { throw JVMFrontendError(message: "JVM default method parameter slot limit exceeded.") }
        var result = JVMFunctionReference(name: (ref?.name ?? method!.name) + "$default", parameters: layout.parameters, result: ref?.result ?? method!.result, owner: ref?.owner ?? method!.owner, ownerIsInterface: ref?.ownerIsInterface == true || method?.isInterface == true, isSuspend: isSuspend)
        result.suspendDefaultMasks = isSuspend ? layout.maskIndices.count : 0
        if ref == nil, let imported = context.jvmImports?.method(for: symbol),
           imported.isInterface, !imported.isStatic, imported.isSuspend,
           imported.kotlinComposeABI == nil, context.jvmImports?.isExtension(symbol) != true,
           let signature = sema.symbols.functionSignature(for: symbol),
           signature.contextParameterTypes.isEmpty,
           let site = sema.symbols.symbol(symbol)?.declSite,
           context.sourceManager.jvmProvenance(of: site.start.file) == .importedClassfile {
            guard let helper = context.jvmImports?.physicalSuspendInterfaceDefaultMethod(
                for: symbol, name: result.name, descriptor: result.suspendABI.descriptor
            ) else {
                throw JVMFrontendError(message: "Missing physical JVM interface suspend default method.")
            }
            result.owner = helper.owner
            result.ownerIsInterface = helper.isInterface
        }
        return result
    }

    func applyDefaults(_ b: JVMFunctionBuilder, parameters: [ValueParamDecl], inputs: [JVMValue], masks: [JVMValue], inline: Bool = false) throws {
        let maskLayout = LeanDefaultMaskLayoutPlanner.authoritativeLayout(paramCount: parameters.count, indices: parameters.count)
        for (i, parameter) in parameters.enumerated() {
            if let expression = parameter.defaultValue {
                let skip = b.label()
                let position = maskLayout.positions[i]
                b.instructions.append(.defaultArgument(masks[position.word], Int32(bitPattern: UInt32(1) << UInt32(position.bit)), skip))
                let composableParam = b.functionSymbol.flatMap { sema.symbols.functionSignature(for: $0) }
                    .map { $0.valueParameterSymbols.indices.contains(i)
                        && sema.composableFunctionParameters.contains($0.valueParameterSymbols[i]) } ?? false
                if composableParam, case .lambdaLiteral = ast.arena.expr(expression) {
                    let value = try b.composeContent(expression)
                    b.instructions.append(.copy(try b.convert(value, to: inputs[i].type), inputs[i]))
                } else if inline, !parameter.isCrossinline, !parameter.isNoinline, case .lambdaLiteral = ast.arena.expr(expression) {
                    _ = try b.closure(expression, destination: inputs[i])
                } else {
                    let source = try b.expression(expression)
                    if !b.terminated {
                        guard let source else { throw JVMFrontendError(message: "Default argument requires a value.") }
                        b.instructions.append(.copy(try b.convert(source, to: inputs[i].type), inputs[i]))
                    }
                }
                b.mark(skip)
            }
            var local = JVMFunctionBuilder.Local(value: inputs[i], mutable: false)
            if let symbol = b.functionSymbol, let signature = sema.symbols.functionSignature(for: symbol) {
                if signature.valueParameterSymbols.indices.contains(i) { local.symbol = signature.valueParameterSymbols[i] }
                if signature.parameterTypes.indices.contains(i), case let .functionType(f) = sema.types.kind(of: signature.parameterTypes[i]) { local.functionType = f }
            }
            b.scopes[0][parameter.name] = local
        }
    }

    func defaultFunction(symbol: SymbolID, declaration: FunDecl, plan: JVMClassPlan?) throws -> JVMFunction {
        let ref = try defaultReference(symbol)
        let continuation: JVMValueType = .reference("kotlin/coroutines/Continuation", nullable: false)
        let physical = ref.isSuspend ? ref.suspendABI : ref
        let fake = FunDecl(range: declaration.range, name: context.interner.intern(ref.name), modifiers: [], valueParams: [], body: .unit, isInline: declaration.isInline)
        let b = JVMFunctionBuilder(program: self, declaration: fake, reference: physical, owner: plan)
        b.isStaticBody = true; b.functionSymbol = symbol
        let values = try physical.parameters.map { try b.value($0) }
        var index = 0
        // @JvmStatic members have no dispatch slot in their $default signature;
        // consuming values[0] as `this` would shift every argument and mask.
        if plan != nil, methods[symbol]?.isStatic != true { b.thisValue = values[index]; index += 1; try b.prepareEnclosingInstances() }
        if declaration.receiverType != nil { b.extensionValue = values[index]; index += 1 }
        if let receiver = b.extensionValue ?? b.thisValue { b.contextualReceivers[SyntheticSymbolScheme.receiverParameterSymbol(for: symbol)] = receiver }
        let inputs = Array(values[index..<(index + declaration.valueParams.count)])
        let maskIndex = index + inputs.count + (ref.isSuspend ? 1 : 0)
        try applyDefaults(b, parameters: declaration.valueParams, inputs: inputs, masks: Array(values[maskIndex..<(values.count - 1)]), inline: declaration.isInline)
        var args = (b.extensionValue.map { [$0] } ?? []) + inputs
        if ref.isSuspend { args.append(values[index + inputs.count]); assert(args.last!.type == continuation) }
        if declaration.isInline {
            b.scopes.append([:])
            switch declaration.body {
            case let .expr(body, _):
                let result = try b.expression(body, discarded: physical.result == .unit)
                if !b.terminated { b.instructions.append(.returnValue(try result.map { try b.convert($0, to: physical.result) })) }
            case let .block(body, _):
                for expression in body where !b.terminated { _ = try b.expression(expression, discarded: true) }
                if !b.terminated { b.instructions.append(.returnValue(nil)) }
            case .unit: throw JVMFrontendError(message: "Inline default function needs a body.")
            }
        } else {
            let result = physical.result == .unit ? nil : try b.value(physical.result)
            if let method = methods[symbol] { b.instructions.append(.foreignCall(ref.isSuspend ? method.suspendABI : method, receiver: b.thisValue, arguments: args, result: result)) }
            else { b.instructions.append(.call(ref.isSuspend ? references[symbol]!.suspendABI : references[symbol]!, args, result)) }
            b.instructions.append(.returnValue(result))
        }
        var f = b.finish(); f.access = 0x1009; f.isInline = declaration.isInline; f.checksParameters = false
        if declaration.isInline && ref.isSuspend { f.inlineContinuation = values[index + inputs.count] }
        return f
    }

    func defaultConstructorMethods(_ plan: JVMClassPlan, symbol: SymbolID, declaration: ConstructorDecl, original: JVMFunction, primary: Bool) throws -> [JVMFunction] {
        let marker: JVMValueType = .reference("kotlin/jvm/internal/DefaultConstructorMarker", nullable: true)
        let masks = LeanDefaultMaskLayoutPlanner.wordCount(paramCount: declaration.valueParams.count)
        let params = original.reference.parameters + Array(repeating: JVMValueType.int, count: masks) + [marker]
        guard params.reduce(1, { $0 + $1.width }) <= 255 else { throw JVMFrontendError(message: "JVM default constructor parameter slot limit exceeded.") }
        let b = try nominalBuilder(plan, name: "<init>", parameters: params)
        b.functionSymbol = symbol; b.beforeDelegation = true
        let values = Array(b.locals.dropFirst()), hidden = original.kotlinParameterOffset
        b.scopes = [[:]]
        if plan.isInner, let outer = plan.outer { try b.bindEnclosingInstance(classes[outer]!, value: values[0]) }
        if !plan.captures.isEmpty { try b.bindCaptureValues(plan.captures, values: Array(values.prefix(plan.captures.count))) }
        let inputs = Array(values.dropFirst(hidden).prefix(declaration.valueParams.count))
        try applyDefaults(b, parameters: declaration.valueParams, inputs: inputs, masks: Array(values.dropFirst(original.reference.parameters.count).prefix(masks)))
        let target = JVMForeignMethod(owner: plan.name, name: "<init>", descriptor: original.reference.descriptor, parameters: original.reference.parameters, result: b.thisValue!.type, isStatic: false, isInterface: false, isAbstract: false)
        b.instructions += [.foreignCall(target, receiver: b.thisValue, arguments: Array(values.prefix(original.reference.parameters.count)), result: nil), .returnValue(nil)]
        var f = b.finish(constructor: true); f.access = access(declaration.modifiers) | 0x1000; f.checksParameters = false
        var results = [f]
        // A primary constructor with all defaults also has a no-arg JVM
        // entry point. Explicit overloads reuse the same mask constructor.
        let hasJvmOverloads = declaration.annotations.contains {
            ["JvmOverloads", "kotlin.jvm.JvmOverloads"].contains($0.name)
        }
        let defaulted = declaration.valueParams.indices.reversed().filter {
            declaration.valueParams[$0].hasDefaultValue
        }
        let automaticNoArg = primary && !plan.isValue && !plan.isInner && !plan.isEnum
            && !declaration.valueParams.isEmpty && defaulted.count == declaration.valueParams.count
            && !plan.constructors.contains(where: { !$0.2 && $0.1.valueParams.isEmpty })
        let counts = hasJvmOverloads ? Array(1...defaulted.count) : (automaticNoArg ? [defaulted.count] : [])
        for count in counts {
            let omitted = Set(defaulted.prefix(count))
            let included = original.reference.parameters.indices.filter { $0 < hidden || !omitted.contains($0 - hidden) }
            let overloadParameters = included.map { original.reference.parameters[$0] }
            let overload = try nominalBuilder(plan, name: "<init>", parameters: overloadParameters)
            let inputs = Dictionary(uniqueKeysWithValues: zip(included, overload.locals.dropFirst()))
            var arguments: [JVMValue] = []
            for (i, parameter) in original.reference.parameters.enumerated() {
                if let input = inputs[i] { arguments.append(input) }
                else { arguments.append(try overload.zero(parameter)) }
            }
            var bits = Array(repeating: UInt32(0), count: masks)
            for index in omitted { bits[index / 32] |= UInt32(1) << UInt32(index % 32) }
            arguments += try overload.maskArguments(bits, constructor: true)
            let target = JVMForeignMethod(owner: plan.name, name: "<init>", descriptor: f.reference.descriptor,
                                          parameters: params, result: overload.thisValue!.type,
                                          isStatic: false, isInterface: false, isAbstract: false)
            overload.instructions += [
                .foreignCall(target, receiver: overload.thisValue, arguments: arguments, result: nil),
                .returnValue(nil)
            ]
            var result = overload.finish(constructor: true)
            result.access = access(declaration.modifiers)
            result.isSynthetic = !hasJvmOverloads
            if hasJvmOverloads {
                result.annotations.append(JVMAnnotation(descriptor: "Lkotlin/jvm/JvmOverloads;", visible: false))
            }
            results.append(result)
        }
        return results
    }
}
