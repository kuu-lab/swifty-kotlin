import Foundation

/// Typed Swift façade for the Lean AndroidX activity `viewModels` classpath
/// and lowering plans. Scan bytes are little-endian and mirror the runtime
/// parser: schema, then the facade, store producer, default-factory producer,
/// and ViewModelLazy class inputs in guard order. Strings are UInt64 byte
/// lengths followed by UTF-8 bytes.
enum LeanAndroidXActivityViewModelPlanner {
    enum Rejection: UInt64 {
        case none = 0
        case incompleteFacade = 1
        case missingEntry = 2
        case missingStoreConstructor = 3
        case missingDefaultFactoryConstructor = 4
        case missingLazyConstructor = 5
    }

    typealias ReceiverSource = LeanBindings.AndroidXActivityViewModel.ReceiverSource
    typealias CallError = LeanBindings.AndroidXActivityViewModel.CallError

    struct EntryIdentity: Equatable {
        let entryShape: Bool
        let staticEntry: Bool
    }

    struct ClasspathPlan: Equatable {
        let compatible: Bool
        let rejection: Rejection
        let observations: UInt64
    }

    struct CallPlan: Equatable {
        let apply: Bool
        let error: CallError
        let receiverSource: ReceiverSource
        let copyProvidedFactory: Bool
        let nullCheckFactory: Bool
        let storeArgumentCount: UInt64
        let lazyArgumentCount: UInt64
        let receiverConversionFirst: Bool
        let fallbackBeforeToken: Bool
        let storeBeforeLazy: Bool
    }

    static func entryIdentity(owner: String, name: String, descriptor: String, isStatic: Bool) -> EntryIdentity {
        var bytes: [UInt8] = []
        JVMClasspathScanEncoding.appendU64(&bytes, 1)
        JVMClasspathScanEncoding.appendString(&bytes, owner)
        JVMClasspathScanEncoding.appendString(&bytes, name)
        JVMClasspathScanEncoding.appendString(&bytes, descriptor)
        JVMClasspathScanEncoding.appendU64(&bytes, isStatic ? 1 : 0)
        let result = requireLeanResult(LeanParser.runScan(AndroidXActivityViewModelMethodIdentityInput(bytes: bytes)))
        precondition(result.wellFormed == 1, "Lean rejected a well-formed AndroidX activity viewModels identity scan")
        return EntryIdentity(entryShape: result.entryShape != 0, staticEntry: result.staticEntry != 0)
    }

    static func classpathPlan(
        facade: JVMClassInfo?,
        storeProducer: JVMClassInfo?,
        defaultFactoryProducer: JVMClassInfo?,
        lazyModel: JVMClassInfo?
    ) -> ClasspathPlan {
        var bytes: [UInt8] = []
        JVMClasspathScanEncoding.appendU64(&bytes, 1)
        JVMClasspathScanEncoding.appendClassInput(&bytes, expectedOwner: JVMAndroidXActivityViewModel.facade, info: facade)
        JVMClasspathScanEncoding.appendClassInput(&bytes, expectedOwner: JVMAndroidXActivityViewModel.storeProducer, info: storeProducer)
        JVMClasspathScanEncoding.appendClassInput(&bytes, expectedOwner: JVMAndroidXActivityViewModel.defaultFactoryProducer, info: defaultFactoryProducer)
        JVMClasspathScanEncoding.appendClassInput(&bytes, expectedOwner: JVMAndroidXActivityViewModel.lazyModel, info: lazyModel)
        let result = requireLeanResult(LeanParser.runScan(AndroidXActivityViewModelClasspathInput(bytes: bytes)))
        precondition(result.wellFormed == 1, "Lean rejected a well-formed AndroidX activity viewModels classpath scan")
        guard let rejection = Rejection(rawValue: result.rejection) else {
            preconditionFailure("Lean returned an unknown AndroidX activity viewModels rejection")
        }
        return ClasspathPlan(
            compatible: result.compatible != 0,
            rejection: rejection,
            observations: result.observations
        )
    }

    static func callPlan(
        hasProvidedValue: Bool,
        hasReceiverExpression: Bool,
        hasImplicitExtension: Bool,
        hasReifiedType: Bool,
        hasFactoryArgument: Bool
    ) -> CallPlan {
        let result = requireLeanResult(LeanParser.runWordBatch([AndroidXActivityViewModelCallPlanInput(
            hasProvidedValue: hasProvidedValue,
            hasReceiverExpression: hasReceiverExpression,
            hasImplicitExtension: hasImplicitExtension,
            hasReifiedType: hasReifiedType,
            hasFactoryArgument: hasFactoryArgument
        )])?.first)
        return CallPlan(
            apply: result.apply,
            error: result.error,
            receiverSource: result.receiverSource,
            copyProvidedFactory: result.copyProvidedFactory,
            nullCheckFactory: result.nullCheckFactory,
            storeArgumentCount: result.storeArgumentCount,
            lazyArgumentCount: result.lazyArgumentCount,
            receiverConversionFirst: result.receiverConversionFirst,
            fallbackBeforeToken: result.fallbackBeforeToken,
            storeBeforeLazy: result.storeBeforeLazy
        )
    }
}
