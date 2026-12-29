import Foundation

enum JVMAndroidXContextService {
    static let facade = "androidx/core/content/ContextKt"
    static let compat = "androidx/core/content/ContextCompat"
    static let name = "getSystemService"

    static func isEntry(owner: String, name: String, descriptor: String) -> Bool {
        LeanAndroidXContextServicePlanner.entryIdentity(
            owner: owner, name: name, descriptor: descriptor, isStatic: false
        ).entryShape
    }

    static func isEntry(_ method: JVMForeignMethod) -> Bool {
        LeanAndroidXContextServicePlanner.entryIdentity(
            owner: method.owner, name: method.name, descriptor: method.descriptor, isStatic: method.isStatic
        ).staticEntry
    }
}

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
        let callPlan = LeanAndroidXContextServicePlanner.callPlan(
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
            guard let receiverValue else {
                preconditionFailure("Lean selected a provided Context receiver without a value")
            }
            resolvedReceiver = receiverValue
        case .expression:
            guard let expression = receiver else {
                preconditionFailure("Lean selected a source Context receiver without an expression")
            }
            resolvedReceiver = try requireValue(expression)
        case .implicitExtension:
            guard let implicitReceiver else {
                preconditionFailure("Lean selected an implicit Context receiver without a value")
            }
            resolvedReceiver = implicitReceiver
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
