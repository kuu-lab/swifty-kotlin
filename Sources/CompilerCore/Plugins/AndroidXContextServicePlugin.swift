import Foundation

extension JVMClasspathIndex {
    var contextServiceMethod: JVMForeignMethod? {
        guard let facade = classes[JVMAndroidXContextService.facade], facade.hasKotlinMetadata else { return nil }
        let compat = classes[JVMAndroidXContextService.compat]
        let plan = LeanAndroidXContextServicePlanner.classpathPlan(
            facade: facade,
            contextPresent: classes["android/content/Context"] != nil,
            compat: compat
        )
        guard plan.compatible,
              let compatMethods = compat?.methods,
              plan.entryIndex.map({ facade.methods.indices.contains($0) }) == true,
              let methodIndex = plan.methodIndex,
              compatMethods.indices.contains(methodIndex)
        else { return nil }
        return compatMethods[methodIndex]
    }

}

struct AndroidXContextServicePlugin: CompilerPlugin {
    static let syntheticFileKey = JVMPluginFileStateKey(pluginID: "androidx.context-service", declaration: "getSystemService")
    var id: String { Self.syntheticFileKey.pluginID }

    func excludesJVMClasspathMethod(_ method: JVMForeignMethod, hasKotlinMetadata: Bool) -> Bool {
        hasKotlinMetadata && JVMAndroidXContextService.isEntry(method)
    }

    func injectSyntheticJVMDeclarations(_ context: JVMPluginSyntheticDeclarationContext) {
        guard context.classpath.contextServiceMethod != nil else { return }
        let source = """
        package androidx.core.content
        inline fun <reified T : Any> android.content.Context.getSystemService(): T? = null
        """
        context.register(source, path: "<kswiftk-jvm-import>/androidx-context-service.kt",
                         key: Self.syntheticFileKey)
    }

    func lowerJVMCall(_ context: JVMPluginCallLoweringContext) throws -> JVMIntrinsicResult? {
        try context.builder.importedContextService(
            context.binding, receiver: context.receiver, receiverValue: context.receiverValue, id: context.expression
        )
    }
}

extension JVMFunctionBuilder {
    func importedContextService(
        _ binding: CallBinding, receiver: ExprID?, receiverValue: JVMValue?, id: ExprID
    ) throws -> JVMIntrinsicResult? {
        guard let imports = context.jvmImports, let file = imports.pluginFile(for: AndroidXContextServicePlugin.syntheticFileKey),
              program.sema.symbols.symbol(binding.chosenCallee)?.declSite?.start.file == file,
              let method = imports.contextServiceMethod else { return nil }
        let implicitReceiver = implicitExtensionReceiver(id)
        let callPlan = LeanAndroidXContextServiceCallPlan.plan(
            hasProvidedValue: receiverValue != nil,
            hasReceiverExpression: receiver != nil,
            hasImplicitExtension: implicitReceiver != nil,
            hasReifiedType: binding.substitutedTypeArguments.first != nil
        )
        guard callPlan.error != .missingReceiver else {
            throw fail("Missing JVM context receiver for getSystemService.", id)
        }
        let resolvedReceiver: JVMValue
        switch callPlan.receiverSource {
        case .providedValue:
            resolvedReceiver = requireLeanResult(receiverValue)
        case .expression:
            resolvedReceiver = try requireValue(requireLeanResult(receiver))
        case .implicitExtension:
            resolvedReceiver = requireLeanResult(implicitReceiver)
        case .none:
            preconditionFailure("Lean did not select a Context receiver source")
        }
        guard callPlan.error != .missingReifiedType else {
            throw fail("getSystemService requires a reified service type.", id)
        }
        guard callPlan.apply, callPlan.argumentCount == 2, callPlan.receiverFirst,
              callPlan.classTokenSecond, callPlan.usesExpressionType,
              let type = binding.substitutedTypeArguments.first else {
            preconditionFailure("Lean produced an inconsistent AndroidX Context service call plan")
        }
        let token = try materializeReifiedToken(type).klass
        return JVMIntrinsicResult(value: try jdkCall(
            method.owner, method.name, method.parameters, method.result, arguments: [resolvedReceiver, token],
            resolved: program.expressionType(id)
        ))
    }
}
