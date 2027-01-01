import Foundation

extension JVMClasspathIndex {
    func isReifiedGlanceAction(_ method: JVMForeignMethod) -> Bool {
        // The classfile access planner requires Kotlin metadata for this
        // reified signature. An ordinary Java method with these names is
        // not the Kotlin projection.
        classes[method.owner]?.hasKotlinMetadata == true
            && Self.matchesClasspathCapabilityMethod(method, probe: GlanceJVMCapabilities.reifiedMethod)
    }

    var glanceActivityAction: (ordinary: JVMForeignMethod, defaults: JVMForeignMethod)? {
        guard let facade = classes[GlanceJVMCapabilities.facadeName],
              GlanceJVMCapabilities.facade.isAvailable(using: {
                  Self.matchesClasspathCapabilityClass(facade, name: GlanceJVMCapabilities.facadeName, probe: $0)
              }) else { return nil }
        let scan = requireLeanResult(LeanJVMGlanceActivityTargets.scan(
            ordinaryMethods: facade.methods,
            defaultArgumentMethods: facade.defaultArgumentMethods,
            ordinaryOwner: \.owner,
            ordinaryName: \.name,
            ordinaryDescriptor: \.descriptor,
            ordinaryIsStatic: \.isStatic,
            defaultName: \.name,
            defaultDescriptor: \.descriptor
        ))
        guard let selection = scan.complete else { return nil }
        return (facade.methods[selection.ordinary], facade.defaultArgumentMethods[selection.defaults])
    }
}

extension JVMFunctionBuilder {
    func importedGlanceActivityAction(
        _ binding: CallBinding, args: [CallArgument], id: ExprID
    ) throws -> JVMIntrinsicResult? {
        guard let imports = context.jvmImports, let file = imports.pluginFile(for: GlancePlugin.syntheticFileKey),
              program.sema.symbols.symbol(binding.chosenCallee)?.declSite?.start.file == file,
              let action = imports.glanceActivityAction else { return nil }
        let type = binding.substitutedTypeArguments.first.map { program.specialized($0) }
        let isConcreteClass = type.map {
            if case .classType = program.sema.types.kind(of: $0) { return true }
            return false
        } ?? false
        let plan = requireLeanResult(LeanJVMGlanceActivityCallPlanner.plan(
            hasTypeArgument: type != nil,
            isConcreteClass: isConcreteClass,
            hasParametersArgument: args.first != nil
        ))
        guard !plan.requiresDiagnostic, let type else {
            throw fail("Glance actionStartActivity requires a concrete Activity class.", id)
        }
        let activity = try javaClass(program.classTokenType(type))

        func slotValue(_ slot: LeanJVMGlanceActivityCallPlanner.Slot) throws -> JVMValue {
            switch slot {
            case .activity:
                return activity
            case .explicitParameters:
                guard let parameters = args.first else {
                    throw fail("Invalid Glance actionStartActivity argument plan.", id)
                }
                return try requireValue(parameters.expr)
            case .zeroParameters:
                return try zero(action.defaults.parameters[1])
            case .defaultMask:
                return try constant(.int(Int32(bitPattern: plan.mask)), .int)
            case .zeroMarker:
                return try zero(action.defaults.parameters[3])
            }
        }

        func lower(target: JVMForeignMethod, abi: String) throws -> JVMIntrinsicResult {
            var arguments: [JVMValue] = []
            arguments.reserveCapacity(plan.arguments.count)
            for slot in plan.arguments {
                arguments.append(try slotValue(slot))
            }
            guard arguments.count == target.parameters.count else {
                throw fail("Invalid Glance actionStartActivity \(abi) ABI plan.", id)
            }
            return JVMIntrinsicResult(value: try jdkCall(
                target.owner, target.name, target.parameters, target.result,
                arguments: arguments
            ))
        }

        switch plan.route {
        case .ordinary:
            return try lower(target: action.ordinary, abi: "ordinary")
        case .default:
            return try lower(target: action.defaults, abi: "default")
        case .none:
            throw fail("Invalid Glance actionStartActivity argument plan.", id)
        }
    }
}
