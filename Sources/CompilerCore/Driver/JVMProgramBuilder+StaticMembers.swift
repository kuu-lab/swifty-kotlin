extension JVMProgramBuilder {
    func isJvmStatic(_ symbol: SymbolID) -> Bool {
        sema.symbols.annotations(for: symbol).contains { annotation in
            annotation.annotationFQName == "kotlin.jvm.JvmStatic" || annotation.annotationFQName == "JvmStatic"
        }
    }

    func jvmStaticMethods(_ plan: JVMClassPlan) throws -> [JVMFunction] {
        guard let companion = classes.values.first(where: { $0.companionOwner == plan.symbol }) else { return [] }
        let candidates = companion.methods.map { declaration, target in
            let symbol = companion.methodSymbols[target.name + target.descriptor]
            return JVMStaticMemberBridgeCandidate(
                hasSymbol: symbol != nil,
                modifierBits: UInt64(UInt32(bitPattern: declaration.modifiers.rawValue)),
                isSuspend: target.isSuspend,
                resultIsUnit: target.result == .unit,
                annotations: symbol.map { sema.symbols.annotations(for: $0).map(\.annotationFQName) } ?? []
            )
        }
        let policies = requireLeanResult(LeanParser.jvmStaticMemberBridgePolicies(
            ownerIsInterface: plan.isInterface,
            candidates: candidates
        ))
        return try zip(companion.methods, policies).compactMap { entry, policy in
            let (declaration, target) = entry
            guard policy.generatesBridge else { return nil }
            guard companion.methodSymbols[target.name + target.descriptor] != nil else {
                throw JVMFrontendError(message: "Missing JVM @JvmStatic companion method symbol.", range: declaration.range)
            }
            let builder = try nominalBuilder(plan, name: target.name, parameters: target.parameters,
                                             result: target.result, staticBody: true)
            builder.isSuspendBody = policy.isSuspend
            let parameters = Array(builder.locals)
            let receiver = try builder.value(.reference(companion.name, nullable: false))
            builder.instructions.append(.getStatic(singletonField(companion), receiver))
            let returned = policy.resultIsUnit ? nil : try builder.value(target.result)
            builder.instructions.append(.foreignCall(target, receiver: receiver, arguments: parameters, result: returned))
            builder.instructions.append(.returnValue(returned))
            var result = builder.finish()
            result.isSuspend = policy.isSuspend
            result.access = policy.access
            result.isSynthetic = policy.isSynthetic
            result.isMetadataHidden = policy.isMetadataHidden
            result.isJvmSynthetic = policy.isJvmSynthetic
            result.checksParameters = policy.checksParameters
            return result
        }
    }
}
