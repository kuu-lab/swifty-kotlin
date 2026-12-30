import Foundation

enum JVMAndroidXActivityViewModel {
    static let facade = "androidx/activity/ActivityViewModelLazyKt"
    static let activity = "androidx/activity/ComponentActivity"
    static let storeProducer = facade + "$viewModels$1"
    static let defaultFactoryProducer = facade + "$viewModels$factoryPromise$1"
    static let lazyModel = "androidx/lifecycle/ViewModelLazy"
    static let function = "kotlin/jvm/functions/Function0"
    static let kClass = "kotlin/reflect/KClass"

    static func isEntry(owner: String, name: String, descriptor: String) -> Bool {
        LeanAndroidXActivityViewModelPlanner.entryIdentity(
            owner: owner, name: name, descriptor: descriptor, isStatic: false
        ).entryShape
    }
}

struct AndroidXLifecyclePlugin: CompilerPlugin {
    static let syntheticFileKey = JVMPluginFileStateKey(pluginID: "androidx.activity-viewmodel", declaration: "viewModels")
    var id: String { Self.syntheticFileKey.pluginID }

    var jvmClasspathSupertypeArgumentRewriteRules: [JVMClasspathSupertypeArgumentRewriteRule] {
        [JVMClasspathSupertypeArgumentRewriteRule(
            parent: "androidx/activity/result/contract/ActivityResultContract",
            replacements: ["java.lang.Void?": "kotlin.Nothing?"]
        )]
    }

    func excludesJVMClasspathMethod(_ method: JVMForeignMethod, hasKotlinMetadata: Bool) -> Bool {
        hasKotlinMetadata && JVMAndroidXActivityViewModel.isEntry(
            owner: method.owner, name: method.name, descriptor: method.descriptor
        )
    }

    func injectSyntheticJVMDeclarations(_ context: JVMPluginSyntheticDeclarationContext) {
        typealias ViewModel = JVMAndroidXActivityViewModel
        let classpath = context.classpath
        let plan = LeanAndroidXActivityViewModelPlanner.classpathPlan(
            facade: classpath.classes[ViewModel.facade],
            storeProducer: classpath.hierarchyClassInfo(ViewModel.storeProducer),
            defaultFactoryProducer: classpath.hierarchyClassInfo(ViewModel.defaultFactoryProducer),
            lazyModel: classpath.hierarchyClassInfo(ViewModel.lazyModel)
        )
        guard plan.compatible else { return }
        let source = """
        package androidx.activity
        inline fun <reified VM : androidx.lifecycle.ViewModel> ComponentActivity.viewModels(
            noinline factoryProducer: (() -> androidx.lifecycle.ViewModelProvider.Factory)? = null
        ): kotlin.Lazy<VM> = null!!
        """
        context.register(source, path: "<kswiftk-jvm-import>/androidx-activity-view-model.kt",
                         key: Self.syntheticFileKey)
    }

    func lowerJVMCall(_ context: JVMPluginCallLoweringContext) throws -> JVMIntrinsicResult? {
        try context.builder.importedActivityViewModel(
            context.binding, args: context.arguments, receiver: context.receiver,
            receiverValue: context.receiverValue, id: context.expression
        )
    }
}

extension JVMFunctionBuilder {
    func importedActivityViewModel(
        _ binding: CallBinding, args: [CallArgument], receiver: ExprID?, receiverValue: JVMValue?, id: ExprID
    ) throws -> JVMIntrinsicResult? {
        guard let file = context.jvmImports?.pluginFile(for: AndroidXLifecyclePlugin.syntheticFileKey),
              program.sema.symbols.symbol(binding.chosenCallee)?.declSite?.start.file == file else { return nil }
        let implicitReceiver = implicitExtensionReceiver(id)
        let callPlan = LeanAndroidXActivityViewModelPlanner.callPlan(
            hasProvidedValue: receiverValue != nil,
            hasReceiverExpression: receiver != nil,
            hasImplicitExtension: implicitReceiver != nil,
            hasReifiedType: binding.substitutedTypeArguments.first != nil,
            hasFactoryArgument: args.first != nil
        )
        let resolvedReceiver: JVMValue?
        switch callPlan.receiverSource {
        case .providedValue:
            guard let receiverValue else {
                preconditionFailure("Lean selected a provided ComponentActivity receiver without a value")
            }
            resolvedReceiver = receiverValue
        case .expression:
            guard let receiver else {
                preconditionFailure("Lean selected a source ComponentActivity receiver without an expression")
            }
            resolvedReceiver = try requireValue(receiver)
        case .implicitExtension:
            guard let implicitReceiver else {
                preconditionFailure("Lean selected an implicit ComponentActivity receiver without a value")
            }
            resolvedReceiver = implicitReceiver
        case .none:
            resolvedReceiver = nil
        }
        guard callPlan.error == .none, let activity = resolvedReceiver,
              let model = binding.substitutedTypeArguments.first
        else { throw fail("viewModels requires a ComponentActivity and a reified ViewModel type.", id) }
        guard callPlan.apply, callPlan.storeArgumentCount == 1, callPlan.lazyArgumentCount == 3,
              callPlan.receiverConversionFirst, callPlan.fallbackBeforeToken, callPlan.storeBeforeLazy
        else {
            preconditionFailure("Lean produced an inconsistent AndroidX activity viewModels call plan")
        }

        typealias ViewModel = JVMAndroidXActivityViewModel
        let activityType = JVMValueType.reference(ViewModel.activity, nullable: false)
        let function = JVMValueType.reference(ViewModel.function, nullable: true)
        let activityArgument = try convert(activity, to: activityType)
        let factory = try value(function)
        let selected = label()
        if callPlan.copyProvidedFactory {
            guard callPlan.nullCheckFactory, let argument = args.first else {
                preconditionFailure("Lean selected a provided viewModels factory without an argument")
            }
            let provided = try convert(requireValue(argument.expr), to: function)
            let missing = try value(.boolean)
            instructions.append(.copy(provided, factory))
            instructions.append(.referenceCompare(.equal, provided, try zero(function), missing))
            instructions.append(.jumpIfFalse(missing, selected))
        } else {
            guard !callPlan.nullCheckFactory else {
                preconditionFailure("Lean emitted a viewModels factory null check without a provided argument")
            }
        }
        let fallback = try constructJDK(ViewModel.defaultFactoryProducer, parameters: [activityType], arguments: [activityArgument])
        instructions.append(.copy(try convert(fallback, to: function), factory))
        mark(selected)

        let token = try materializeReifiedToken(model).klass
        let kClass = JVMValueType.reference(ViewModel.kClass, nullable: false)
        guard let modelClass = try jdkCall("kotlin/jvm/internal/Reflection", "getOrCreateKotlinClass",
                                           [token.type], kClass, arguments: [token])
        else { throw fail("Missing JVM ViewModel class token.", id) }
        let store = try constructJDK(ViewModel.storeProducer, parameters: [activityType], arguments: [activityArgument])
        let lazy = try constructJDK(ViewModel.lazyModel, parameters: [kClass, function, function],
                                    arguments: [modelClass, convert(store, to: function), factory])
        return JVMIntrinsicResult(value: try convert(lazy, to: .reference("kotlin/Lazy", nullable: false)))
    }
}
