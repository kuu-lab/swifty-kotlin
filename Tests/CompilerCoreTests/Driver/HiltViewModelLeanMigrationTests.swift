import Testing
@testable import CompilerCore

@Suite("Hilt ViewModel Lean migration")
struct HiltViewModelLeanMigrationTests {
    private let storeOwner = "Landroidx/lifecycle/ViewModelStoreOwner;"
    private let composer = "Landroidx/compose/runtime/Composer;"
    private let factory = "Landroidx/lifecycle/ViewModelProvider$Factory;"
    private let model = "Landroidx/lifecycle/ViewModel;"
    private let extras = "Landroidx/lifecycle/viewmodel/CreationExtras;"

    private var legacyReifiedDescriptor: String {
        "(\(storeOwner)\(composer)II)\(model)"
    }

    private var keyedReifiedDescriptor: String {
        "(\(storeOwner)Ljava/lang/String;\(composer)II)\(model)"
    }

    private var ownerDescriptor: String {
        "(\(composer)I)\(storeOwner)"
    }

    private var factoryDescriptor: String {
        "(\(storeOwner)\(composer)I)\(factory)"
    }

    private var modelDescriptor: String {
        "(Ljava/lang/Class;\(storeOwner)Ljava/lang/String;\(factory)\(extras)\(composer)II)\(model)"
    }

    private func method(
        owner: String,
        name: String,
        descriptor: String,
        isStatic: Bool,
        isProtected: Bool = false,
        isPackagePrivate: Bool = false
    ) -> JVMForeignMethod {
        JVMForeignMethod(
            owner: owner,
            name: name,
            descriptor: descriptor,
            parameters: [],
            result: .unit,
            isStatic: isStatic,
            isInterface: false,
            isAbstract: false,
            isProtected: isProtected,
            isPackagePrivate: isPackagePrivate
        )
    }

    private func classInfo(
        owner: String,
        methods: [JVMForeignMethod],
        facade: Bool? = nil
    ) -> JVMClassInfo {
        JVMClassInfo(
            name: owner,
            flags: 0,
            superclass: nil,
            interfaces: [],
            methods: methods,
            genericSignature: nil,
            isKotlinFileFacade: facade
        )
    }

    private func canonicalInputs(
        reifiedStatic: Bool = true,
        reifiedProtected: Bool = false,
        reifiedPackagePrivate: Bool = false,
        reifiedDescriptor: String? = nil,
        includeReified: Bool = true,
        includeOwner: Bool = true,
        includeFactory: Bool = true,
        includeModel: Bool = true,
        hiltFacadeStatus: Bool? = true
    ) -> (hilt: JVMClassInfo, owner: JVMClassInfo, model: JVMClassInfo) {
        let hiltOwner = JVMClasspathIndex.hiltFacade
        var hiltMethods: [JVMForeignMethod] = []
        if includeReified {
            hiltMethods.append(method(
                owner: hiltOwner,
                name: "hiltViewModel",
                descriptor: reifiedDescriptor ?? legacyReifiedDescriptor,
                isStatic: reifiedStatic,
                isProtected: reifiedProtected,
                isPackagePrivate: reifiedPackagePrivate
            ))
        }
        if includeFactory {
            hiltMethods.append(method(owner: hiltOwner, name: "createHiltViewModelFactory", descriptor: factoryDescriptor, isStatic: true))
        }
        let localOwner = JVMClasspathIndex.localOwner
        let ownerMethods = includeOwner
            ? [method(owner: localOwner, name: "getCurrent", descriptor: ownerDescriptor, isStatic: false)]
            : []
        let viewModelOwner = JVMClasspathIndex.viewModelFacade
        let modelMethods = includeModel
            ? [method(owner: viewModelOwner, name: "viewModel", descriptor: modelDescriptor, isStatic: true)]
            : []
        return (
            hilt: classInfo(owner: hiltOwner, methods: hiltMethods, facade: hiltFacadeStatus),
            owner: classInfo(owner: localOwner, methods: ownerMethods),
            model: classInfo(owner: viewModelOwner, methods: modelMethods)
        )
    }

    private func plan(
        hasComposeRuntime: Bool = true,
        inputs: (hilt: JVMClassInfo?, owner: JVMClassInfo?, model: JVMClassInfo?)
    ) -> LeanHiltViewModelPlanner.ClasspathPlan {
        LeanHiltViewModelPlanner.classpathPlan(
            hasComposeRuntime: hasComposeRuntime,
            hiltFacade: inputs.hilt,
            localOwner: inputs.owner,
            viewModelFacade: inputs.model
        )
    }

    @Test("Reified method identity distinguishes legacy, keyed, and unrelated shapes")
    func reifiedIdentityVersions() {
        #expect(LeanHiltViewModelPlanner.classifyReified(
            owner: JVMClasspathIndex.hiltFacade,
            name: "hiltViewModel",
            descriptor: legacyReifiedDescriptor
        ) == .legacy)
        #expect(LeanHiltViewModelPlanner.classifyReified(
            owner: JVMClasspathIndex.hiltFacade,
            name: "hiltViewModel",
            descriptor: keyedReifiedDescriptor
        ) == .keyed)
        #expect(LeanHiltViewModelPlanner.classifyReified(
            owner: JVMClasspathIndex.hiltFacade,
            name: "hiltViewModel",
            descriptor: "(\(storeOwner)\(composer)I)\(model)"
        ) == .none)
        #expect(LeanHiltViewModelPlanner.classifyReified(
            owner: "androidx/hilt/navigation/compose/OtherKt",
            name: "hiltViewModel",
            descriptor: legacyReifiedDescriptor
        ) == .none)
        #expect(JVMClasspathIndex.isReifiedHiltViewModel(
            owner: JVMClasspathIndex.hiltFacade,
            name: "hiltViewModel",
            descriptor: legacyReifiedDescriptor
        ))
        #expect(!JVMClasspathIndex.isReifiedHiltViewModel(
            owner: JVMClasspathIndex.hiltFacade,
            name: "hiltViewModel",
            descriptor: keyedReifiedDescriptor
        ))
    }

    @Test("Canonical classpath selects all compatible methods")
    func compatibleClasspathSelection() {
        let inputs = canonicalInputs()
        let result = plan(inputs: (inputs.hilt, inputs.owner, inputs.model))
        #expect(result.compatible)
        #expect(result.version == .legacy)
        #expect(result.rejection == .none)
        #expect(result.reifiedIndex == 0)
        #expect(result.ownerIndex == 0)
        #expect(result.factoryIndex == 1)
        #expect(result.modelIndex == 0)
    }

    @Test("Missing Compose runtime and incomplete facade metadata are rejected")
    func facadeAndRuntimeRejection() {
        let inputs = canonicalInputs()
        #expect(plan(hasComposeRuntime: false, inputs: (inputs.hilt, inputs.owner, inputs.model)).rejection == .noComposeRuntime)
        #expect(plan(inputs: (nil, inputs.owner, inputs.model)).rejection == .incompleteFacade)
        let nonFacade = canonicalInputs(hiltFacadeStatus: false)
        #expect(plan(inputs: (nonFacade.hilt, nonFacade.owner, nonFacade.model)).rejection == .incompleteFacade)
        let unknownFacade = canonicalInputs(hiltFacadeStatus: nil)
        #expect(plan(inputs: (unknownFacade.hilt, unknownFacade.owner, unknownFacade.model)).rejection == .incompleteFacade)
    }

    @Test("Staticness, visibility, keyed version, and member gaps reject distinctly")
    func memberRejectionMatrix() {
        do {
            let inputs = canonicalInputs(reifiedStatic: false)
            let result = plan(inputs: (inputs.hilt, inputs.owner, inputs.model))
            #expect(result.rejection == .reifiedWrongStaticness)
            #expect(!result.compatible)
        }
        do {
            let inputs = canonicalInputs(reifiedProtected: true)
            #expect(plan(inputs: (inputs.hilt, inputs.owner, inputs.model)).rejection == .reifiedInaccessible)
        }
        do {
            // Package-private rows are normally filtered before classpath indexing;
            // the Lean selection keeps the production visibility rule and exposes
            // this malformed shape through observation bits instead.
            let inputs = canonicalInputs(reifiedPackagePrivate: true)
            let result = plan(inputs: (inputs.hilt, inputs.owner, inputs.model))
            #expect(result.compatible)
            #expect(result.observations & 16 != 0)
        }
        do {
            let inputs = canonicalInputs(reifiedDescriptor: keyedReifiedDescriptor)
            let result = plan(inputs: (inputs.hilt, inputs.owner, inputs.model))
            #expect(result.version == .keyed)
            #expect(result.rejection == .unsupportedKeyedVersion)
        }
        do {
            let wrongDescriptor = "(\(storeOwner)\(composer)I)\(model)"
            let inputs = canonicalInputs(reifiedDescriptor: wrongDescriptor)
            let result = plan(inputs: (inputs.hilt, inputs.owner, inputs.model))
            #expect(result.rejection == .missingReified)
            #expect(result.observations & 8 != 0)
        }
        do {
            let inputs = canonicalInputs(includeReified: false)
            #expect(plan(inputs: (inputs.hilt, inputs.owner, inputs.model)).rejection == .missingReified)
        }
        do {
            let inputs = canonicalInputs(includeOwner: false)
            #expect(plan(inputs: (inputs.hilt, inputs.owner, inputs.model)).rejection == .missingOwnerAccessor)
        }
        do {
            let inputs = canonicalInputs(includeFactory: false)
            #expect(plan(inputs: (inputs.hilt, inputs.owner, inputs.model)).rejection == .missingFactory)
        }
        do {
            let inputs = canonicalInputs(includeModel: false)
            #expect(plan(inputs: (inputs.hilt, inputs.owner, inputs.model)).rejection == .missingViewModel)
        }
    }

    @Test("Explicit and default owner call plans preserve null key, extras, and mask")
    func ownerCallPlans() {
        let explicit = LeanHiltViewModelPlanner.callPlan(hasExplicitOwner: true, hasComposer: true, hasReifiedType: true)
        #expect(explicit.apply)
        #expect(explicit.error == .none)
        #expect(explicit.ownerSource == .explicit)
        #expect(!explicit.useLocalNullCheck)
        #expect(explicit.keyIsNull)
        #expect(explicit.extrasAreNull)
        #expect(explicit.defaultMask == 16)
        #expect(explicit.defaultMaskWord == 0)

        let local = LeanHiltViewModelPlanner.callPlan(hasExplicitOwner: false, hasComposer: true, hasReifiedType: true)
        #expect(local.apply)
        #expect(local.ownerSource == .local)
        #expect(local.useLocalNullCheck)
        #expect(local.defaultMask == 16)
        #expect(local.defaultMaskWord == 0)
    }

    @Test("Composer and reified type requirements precede mask validation")
    func invalidCallInputs() {
        let missingComposer = LeanHiltViewModelPlanner.callPlan(hasExplicitOwner: false, hasComposer: false, hasReifiedType: true)
        #expect(!missingComposer.apply)
        #expect(missingComposer.error == .missingComposerOrType)
        let missingType = LeanHiltViewModelPlanner.callPlan(hasExplicitOwner: false, hasComposer: true, hasReifiedType: false)
        #expect(missingType.error == .missingComposerOrType)
    }

    @Test("Default mask accepts the in-word boundary and rejects out-of-range shapes")
    func defaultMaskBoundary() {
        let width32 = LeanHiltViewModelPlanner.callPlan(
            hasExplicitOwner: false,
            hasComposer: true,
            hasReifiedType: true,
            parameterCount: 32,
            defaultIndex: 31,
            maskBitWidth: 32
        )
        #expect(width32.apply)
        #expect(width32.defaultMask == UInt64(1) << 31)
        #expect(width32.defaultMaskWord == 0)

        let outsideParameters = LeanHiltViewModelPlanner.callPlan(
            hasExplicitOwner: false,
            hasComposer: true,
            hasReifiedType: true,
            parameterCount: 5,
            defaultIndex: 5,
            maskBitWidth: 32
        )
        #expect(!outsideParameters.apply)
        #expect(outsideParameters.error == .invalidDefaultMask)

        let overflowingMask = LeanHiltViewModelPlanner.callPlan(
            hasExplicitOwner: false,
            hasComposer: true,
            hasReifiedType: true,
            parameterCount: 33,
            defaultIndex: 32,
            maskBitWidth: 32
        )
        #expect(!overflowingMask.apply)
        #expect(overflowingMask.error == .invalidDefaultMask)
    }
}
