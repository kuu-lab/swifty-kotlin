import Foundation

extension JVMClasspathIndex {
    static let hiltFacade = "androidx/hilt/navigation/compose/HiltViewModelKt"
    static let viewModelFacade = "androidx/lifecycle/viewmodel/compose/ViewModelKt"
    static let localOwner = "androidx/lifecycle/viewmodel/compose/LocalViewModelStoreOwner"
    static let storeOwner = "Landroidx/lifecycle/ViewModelStoreOwner;"
    static let factory = "Landroidx/lifecycle/ViewModelProvider$Factory;"
    static let model = "Landroidx/lifecycle/ViewModel;"
    static let extras = "Landroidx/lifecycle/viewmodel/CreationExtras;"
    static let composerType = "Landroidx/compose/runtime/Composer;"

    static func isReifiedHiltViewModel(owner: String, name: String, descriptor: String) -> Bool {
        LeanHiltViewModelPlanner.classifyReified(owner: owner, name: name, descriptor: descriptor) == .legacy
    }

    private func selectedHiltMethod(_ index: Int?, in methods: [JVMForeignMethod]) -> JVMForeignMethod? {
        guard let index, methods.indices.contains(index) else { return nil }
        return methods[index]
    }

    var hiltViewModelMethods: (owner: JVMForeignMethod, factory: JVMForeignMethod, model: JVMForeignMethod)? {
        let facade = classes[Self.hiltFacade]
        let localOwnerInfo = classes[Self.localOwner]
        let viewModelFacade = classes[Self.viewModelFacade]
        let plan = LeanHiltViewModelPlanner.classpathPlan(
            hasComposeRuntime: hasComposeRuntime,
            hiltFacade: facade,
            localOwner: localOwnerInfo,
            viewModelFacade: viewModelFacade
        )
        guard plan.compatible,
              let facadeMethods = facade?.methods,
              let ownerMethods = localOwnerInfo?.methods,
              let modelMethods = viewModelFacade?.methods,
              plan.reifiedIndex.map({ facadeMethods.indices.contains($0) }) == true,
              let owner = selectedHiltMethod(plan.ownerIndex, in: ownerMethods),
              let factory = selectedHiltMethod(plan.factoryIndex, in: facadeMethods),
              let model = selectedHiltMethod(plan.modelIndex, in: modelMethods)
        else { return nil }
        return (owner, factory, model)
    }

    func injectHiltViewModel(into ctx: CompilationContext) {
        guard hiltViewModelMethods != nil else { return }
        let source = """
        package androidx.hilt.navigation.compose
        @androidx.compose.runtime.Composable
        inline fun <reified VM : androidx.lifecycle.ViewModel> hiltViewModel(
            viewModelStoreOwner: androidx.lifecycle.ViewModelStoreOwner = null!!
        ): VM = null!!
        """
        hiltViewModelFile = ctx.sourceManager.addFile(
            path: "<kswiftk-jvm-import>/androidx-hilt-view-model.kt",
            contents: Data(source.utf8), origin: .residualStdlib
        )
    }
}

extension JVMFunctionBuilder {
    func importedHiltViewModel(
        _ binding: CallBinding, args: [CallArgument], expectedResult: JVMValueType?, id: ExprID
    ) throws -> JVMIntrinsicResult? {
        guard let imports = context.jvmImports, let file = imports.hiltViewModelFile,
              program.sema.symbols.symbol(binding.chosenCallee)?.declSite?.start.file == file,
              let methods = imports.hiltViewModelMethods else { return nil }
        let callPlan = LeanHiltViewModelPlanner.callPlan(
            hasExplicitOwner: args.first != nil,
            hasComposer: activeComposer != nil,
            hasReifiedType: binding.substitutedTypeArguments.first != nil
        )
        guard callPlan.error == .none else {
            throw fail("hiltViewModel requires an active Composer and reified ViewModel type.", id)
        }
        guard callPlan.keyIsNull, callPlan.extrasAreNull, callPlan.defaultMaskWord == 0,
              let composer = activeComposer, let type = binding.substitutedTypeArguments.first else {
            preconditionFailure("Lean produced an inconsistent Hilt ViewModel call plan")
        }
        let unchanged = try constant(.int(0), .int)
        let owner: JVMValue
        switch callPlan.ownerSource {
        case .explicit:
            guard let argument = args.first else {
                preconditionFailure("Lean selected an explicit Hilt owner without an argument")
            }
            owner = try requireValue(argument.expr)
        case .local:
            guard callPlan.useLocalNullCheck else {
                preconditionFailure("Lean selected the local Hilt owner without its null check")
            }
            let receiver = try value(.reference(methods.owner.owner, nullable: false))
            instructions.append(.getStatic(JVMField(owner: methods.owner.owner, name: "INSTANCE", type: receiver.type, access: 0x0019), receiver))
            let result = try jdkCall(methods.owner.owner, methods.owner.name, methods.owner.parameters,
                                     methods.owner.result, receiver: receiver, arguments: [composer, unchanged])!
            let present = label()
            let missing = try value(.boolean)
            instructions.append(.referenceCompare(.equal, result, try zero(result.type), missing))
            instructions.append(.jumpIfFalse(missing, present))
            let message = try constant(.string("No ViewModelStoreOwner was provided via LocalViewModelStoreOwner"), .string)
            instructions.append(.throwValue(try constructJDK("java/lang/IllegalStateException", parameters: [.string], arguments: [message])))
            mark(present)
            owner = result
        case .none:
            preconditionFailure("Lean did not select a Hilt ViewModel owner source")
        }
        let factory = try jdkCall(methods.factory.owner, methods.factory.name, methods.factory.parameters,
                                  methods.factory.result, arguments: [owner, composer, unchanged])!
        let token = try materializeReifiedToken(type).klass
        let key = try zero(methods.model.parameters[2])
        let extras = try zero(methods.model.parameters[4])
        // The fifth source parameter defaults to the owner's CreationExtras.
        guard callPlan.defaultMask <= UInt64(UInt32.max) else {
            preconditionFailure("Lean produced a Hilt default mask outside the JVM Int range")
        }
        let defaults = try constant(.int(Int32(bitPattern: UInt32(callPlan.defaultMask))), .int)
        let result = try jdkCall(methods.model.owner, methods.model.name, methods.model.parameters, methods.model.result,
                                 arguments: [token, owner, key, factory, extras, composer, unchanged, defaults],
                                 resolved: expectedResult ?? program.expressionType(id))
        return JVMIntrinsicResult(value: result)
    }
}
