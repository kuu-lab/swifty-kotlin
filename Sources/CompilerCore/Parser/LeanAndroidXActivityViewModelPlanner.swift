import CompilerJVMABI

/// Typed Swift façade for the Lean AndroidX activity `viewModels` classpath plan. Scan bytes are little-endian and mirror the runtime
/// parser: schema, then the facade, store producer, default-factory producer,
/// and ViewModelLazy class inputs in guard order. Strings are UInt64 byte
/// lengths followed by UTF-8 bytes.
package enum LeanAndroidXActivityViewModelPlanner {
    package enum Rejection: Hashable {
        case none, incompleteFacade, missingEntry, missingStoreConstructor, missingDefaultFactoryConstructor, missingLazyConstructor

        fileprivate init?(rawValue: UInt64) {
            switch rawValue {
            case 0: self = .none
            case 1: self = .incompleteFacade
            case 2: self = .missingEntry
            case 3: self = .missingStoreConstructor
            case 4: self = .missingDefaultFactoryConstructor
            case 5: self = .missingLazyConstructor
            default: return nil
            }
        }
    }

    struct EntryIdentity: Equatable {
        let entryShape: Bool
        let staticEntry: Bool
    }

    package struct ClasspathPlan: Equatable {
        package let compatible: Bool
        package let rejection: Rejection
        let observations: UInt64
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

    package static func classpathPlan(
        facade: CompilerJVMABI.JVMClassInfo?,
        storeProducer: CompilerJVMABI.JVMClassInfo?,
        defaultFactoryProducer: CompilerJVMABI.JVMClassInfo?,
        lazyModel: CompilerJVMABI.JVMClassInfo?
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
}

package enum JVMAndroidXActivityViewModel {
    package static let facade = "androidx/activity/ActivityViewModelLazyKt"
    package static let activity = "androidx/activity/ComponentActivity"
    package static let storeProducer = facade + "$viewModels$1"
    package static let defaultFactoryProducer = facade + "$viewModels$factoryPromise$1"
    package static let lazyModel = "androidx/lifecycle/ViewModelLazy"
    package static let function = "kotlin/jvm/functions/Function0"
    package static let kClass = "kotlin/reflect/KClass"

    package static func isEntry(owner: String, name: String, descriptor: String) -> Bool {
        LeanAndroidXActivityViewModelPlanner.entryIdentity(
            owner: owner, name: name, descriptor: descriptor, isStatic: false
        ).entryShape
    }
}
