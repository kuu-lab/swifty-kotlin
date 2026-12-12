import Testing
@testable import CompilerCore

@Suite("AndroidX activity viewModels Lean migration")
struct AndroidXActivityViewModelLeanMigrationTests {
    private let activityType = "Landroidx/activity/ComponentActivity;"
    private let functionType = "Lkotlin/jvm/functions/Function0;"
    private let kClassType = "Lkotlin/reflect/KClass;"
    private let lazyType = "Lkotlin/Lazy;"

    private var entryDescriptor: String {
        "(\(activityType)\(functionType))\(lazyType)"
    }

    private var producerConstructorDescriptor: String {
        "(\(activityType))V"
    }

    private var lazyConstructorDescriptor: String {
        "(\(kClassType)\(functionType)\(functionType))V"
    }

    private func method(
        owner: String,
        name: String = "viewModels",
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

    private func constructor(
        owner: String,
        descriptor: String,
        isProtected: Bool = false,
        isPackagePrivate: Bool = false
    ) -> JVMForeignMethod {
        method(owner: owner, name: "<init>", descriptor: descriptor, isStatic: false, isProtected: isProtected, isPackagePrivate: isPackagePrivate)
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
        entryStatic: Bool = true,
        includeEntry: Bool = true,
        facadeStatus: Bool? = true,
        storeConstructors: [JVMForeignMethod]? = nil,
        defaultFactoryConstructors: [JVMForeignMethod]? = nil,
        lazyConstructors: [JVMForeignMethod]? = nil
    ) -> (facade: JVMClassInfo, store: JVMClassInfo, defaultFactory: JVMClassInfo, lazyModel: JVMClassInfo) {
        typealias ViewModel = JVMAndroidXActivityViewModel
        var facadeMethods: [JVMForeignMethod] = [
            method(owner: ViewModel.facade, name: "unrelated", descriptor: "()V", isStatic: true)
        ]
        if includeEntry {
            facadeMethods.append(method(owner: ViewModel.facade, descriptor: entryDescriptor, isStatic: entryStatic))
        }
        return (
            facade: classInfo(owner: ViewModel.facade, methods: facadeMethods, facade: facadeStatus),
            store: classInfo(
                owner: ViewModel.storeProducer,
                methods: storeConstructors ?? [constructor(owner: ViewModel.storeProducer, descriptor: producerConstructorDescriptor)]
            ),
            defaultFactory: classInfo(
                owner: ViewModel.defaultFactoryProducer,
                methods: defaultFactoryConstructors ?? [constructor(owner: ViewModel.defaultFactoryProducer, descriptor: producerConstructorDescriptor)]
            ),
            lazyModel: classInfo(
                owner: ViewModel.lazyModel,
                methods: lazyConstructors ?? [constructor(owner: ViewModel.lazyModel, descriptor: lazyConstructorDescriptor)]
            )
        )
    }

    private func plan(
        facade: JVMClassInfo?,
        store: JVMClassInfo?,
        defaultFactory: JVMClassInfo?,
        lazyModel: JVMClassInfo?
    ) -> LeanAndroidXActivityViewModelPlanner.ClasspathPlan {
        LeanAndroidXActivityViewModelPlanner.classpathPlan(
            facade: facade, storeProducer: store, defaultFactoryProducer: defaultFactory, lazyModel: lazyModel
        )
    }

    private func plan(_ inputs: (facade: JVMClassInfo, store: JVMClassInfo, defaultFactory: JVMClassInfo, lazyModel: JVMClassInfo)) -> LeanAndroidXActivityViewModelPlanner.ClasspathPlan {
        plan(facade: inputs.facade, store: inputs.store, defaultFactory: inputs.defaultFactory, lazyModel: inputs.lazyModel)
    }

    @Test("Facade entry identity preserves owner, name, and exact descriptor")
    func entryIdentity() {
        typealias ViewModel = JVMAndroidXActivityViewModel
        #expect(ViewModel.isEntry(owner: ViewModel.facade, name: "viewModels", descriptor: entryDescriptor))
        #expect(!ViewModel.isEntry(owner: "androidx/activity/OtherKt", name: "viewModels", descriptor: entryDescriptor))
        #expect(!ViewModel.isEntry(owner: ViewModel.facade, name: "viewModel", descriptor: entryDescriptor))
        #expect(!ViewModel.isEntry(owner: ViewModel.facade, name: "viewModels", descriptor: "(\(activityType))\(lazyType)"))
    }

    @Test("Canonical classpath with facade entry and three constructors is compatible")
    func compatibleSelection() {
        let inputs = canonicalInputs()
        let result = plan(inputs)
        #expect(result.compatible)
        #expect(result.rejection == .none)
        #expect(result.observations == 0)
    }

    @Test("Facade metadata and entry rejections keep the production guard order")
    func facadeRejectionMatrix() {
        let inputs = canonicalInputs()
        #expect(plan(facade: nil, store: inputs.store, defaultFactory: inputs.defaultFactory, lazyModel: inputs.lazyModel).rejection == .incompleteFacade)

        let nonFacade = canonicalInputs(facadeStatus: false)
        #expect(plan(nonFacade).rejection == .incompleteFacade)

        let noEntry = canonicalInputs(includeEntry: false)
        #expect(plan(noEntry).rejection == .missingEntry)

        let instanceEntry = canonicalInputs(entryStatic: false)
        let instanceResult = plan(instanceEntry)
        #expect(instanceResult.rejection == .missingEntry)
        #expect(instanceResult.observations & 1 != 0)
    }

    @Test("Constructor rejections follow store, default factory, and lazy model order")
    func constructorRejectionMatrix() {
        let inputs = canonicalInputs()
        typealias ViewModel = JVMAndroidXActivityViewModel

        #expect(plan(facade: inputs.facade, store: nil, defaultFactory: inputs.defaultFactory, lazyModel: inputs.lazyModel).rejection == .missingStoreConstructor)

        let noStoreConstructor = canonicalInputs(storeConstructors: [])
        #expect(plan(noStoreConstructor).rejection == .missingStoreConstructor)

        let wrongStoreDescriptor = canonicalInputs(storeConstructors: [
            constructor(owner: ViewModel.storeProducer, descriptor: "()V")
        ])
        #expect(plan(wrongStoreDescriptor).rejection == .missingStoreConstructor)

        let noDefaultFactory = canonicalInputs(defaultFactoryConstructors: [])
        #expect(plan(noDefaultFactory).rejection == .missingDefaultFactoryConstructor)

        let noLazy = canonicalInputs(lazyConstructors: [])
        #expect(plan(noLazy).rejection == .missingLazyConstructor)

        let producerShapedLazy = canonicalInputs(lazyConstructors: [
            constructor(owner: ViewModel.lazyModel, descriptor: producerConstructorDescriptor)
        ])
        #expect(plan(producerShapedLazy).rejection == .missingLazyConstructor)
    }

    @Test("Protected constructor rows are invisible while package-private rows stay eligible")
    func constructorVisibility() {
        typealias ViewModel = JVMAndroidXActivityViewModel
        let protectedOnly = canonicalInputs(storeConstructors: [
            constructor(owner: ViewModel.storeProducer, descriptor: producerConstructorDescriptor, isProtected: true)
        ])
        let protectedResult = plan(protectedOnly)
        #expect(protectedResult.rejection == .missingStoreConstructor)
        #expect(protectedResult.observations & 2 != 0)

        let packagePrivate = canonicalInputs(storeConstructors: [
            constructor(owner: ViewModel.storeProducer, descriptor: producerConstructorDescriptor, isPackagePrivate: true)
        ])
        let packageResult = plan(packagePrivate)
        #expect(packageResult.compatible)
        #expect(packageResult.observations & 8 != 0)
    }

    @Test("Observation bits report duplicate entries and missing host classes without changing compatibility")
    func observationBits() {
        typealias ViewModel = JVMAndroidXActivityViewModel
        let inputs = canonicalInputs()
        var duplicated = inputs
        duplicated.facade.methods.append(method(owner: ViewModel.facade, descriptor: entryDescriptor, isStatic: true))
        let duplicatedResult = plan(duplicated)
        #expect(duplicatedResult.compatible)
        #expect(duplicatedResult.observations & 4 != 0)

        #expect(plan(facade: inputs.facade, store: nil, defaultFactory: inputs.defaultFactory, lazyModel: inputs.lazyModel).observations & 16 != 0)
        #expect(plan(facade: inputs.facade, store: inputs.store, defaultFactory: nil, lazyModel: inputs.lazyModel).observations & 32 != 0)
        #expect(plan(facade: inputs.facade, store: inputs.store, defaultFactory: inputs.defaultFactory, lazyModel: nil).observations & 64 != 0)
    }

    @Test("Injection is skipped when the classpath lacks the constructor ABI")
    func injectionNegative() {
        let index = JVMClasspathIndex()
        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: "ActivityViewModel",
                inputs: ["main.kt"],
                outputPath: "/tmp/activity-view-model.jar",
                emit: .jvmJar,
                target: .hostDefault()
            ),
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        index.injectActivityViewModel(into: context)
        #expect(index.activityViewModelFile == nil)
    }

    @Test("Lowering plan preserves receiver priority")
    func loweringReceiverPriority() {
        let provided = LeanAndroidXActivityViewModelPlanner.callPlan(
            hasProvidedValue: true, hasReceiverExpression: true, hasImplicitExtension: true,
            hasReifiedType: true, hasFactoryArgument: false
        )
        #expect(provided.apply)
        #expect(provided.error == .none)
        #expect(provided.receiverSource == .providedValue)

        let expression = LeanAndroidXActivityViewModelPlanner.callPlan(
            hasProvidedValue: false, hasReceiverExpression: true, hasImplicitExtension: true,
            hasReifiedType: true, hasFactoryArgument: false
        )
        #expect(expression.receiverSource == .expression)

        let implicit = LeanAndroidXActivityViewModelPlanner.callPlan(
            hasProvidedValue: false, hasReceiverExpression: false, hasImplicitExtension: true,
            hasReifiedType: true, hasFactoryArgument: false
        )
        #expect(implicit.receiverSource == .implicitExtension)
    }

    @Test("Lowering error combines a missing receiver and a missing reified type into the production diagnostic")
    func loweringErrorCombination() {
        let missingBoth = LeanAndroidXActivityViewModelPlanner.callPlan(
            hasProvidedValue: false, hasReceiverExpression: false, hasImplicitExtension: false,
            hasReifiedType: false, hasFactoryArgument: false
        )
        #expect(!missingBoth.apply)
        #expect(missingBoth.error == .missingReceiverOrReifiedType)
        #expect(missingBoth.receiverSource == .none)

        let missingType = LeanAndroidXActivityViewModelPlanner.callPlan(
            hasProvidedValue: false, hasReceiverExpression: true, hasImplicitExtension: false,
            hasReifiedType: false, hasFactoryArgument: false
        )
        #expect(!missingType.apply)
        #expect(missingType.error == .missingReceiverOrReifiedType)
        #expect(missingType.receiverSource == .expression)

        let missingReceiver = LeanAndroidXActivityViewModelPlanner.callPlan(
            hasProvidedValue: false, hasReceiverExpression: false, hasImplicitExtension: false,
            hasReifiedType: true, hasFactoryArgument: false
        )
        #expect(!missingReceiver.apply)
        #expect(missingReceiver.error == .missingReceiverOrReifiedType)
    }

    @Test("Factory producer lowering distinguishes a provided argument from an omitted default")
    func factoryProducerPlan() {
        let provided = LeanAndroidXActivityViewModelPlanner.callPlan(
            hasProvidedValue: false, hasReceiverExpression: true, hasImplicitExtension: false,
            hasReifiedType: true, hasFactoryArgument: true
        )
        #expect(provided.apply)
        #expect(provided.copyProvidedFactory)
        #expect(provided.nullCheckFactory)
        #expect(provided.storeArgumentCount == 1)
        #expect(provided.lazyArgumentCount == 3)
        #expect(provided.receiverConversionFirst)
        #expect(provided.fallbackBeforeToken)
        #expect(provided.storeBeforeLazy)

        let omitted = LeanAndroidXActivityViewModelPlanner.callPlan(
            hasProvidedValue: false, hasReceiverExpression: true, hasImplicitExtension: false,
            hasReifiedType: true, hasFactoryArgument: false
        )
        #expect(omitted.apply)
        #expect(!omitted.copyProvidedFactory)
        #expect(!omitted.nullCheckFactory)
        #expect(omitted.storeArgumentCount == 1)
        #expect(omitted.lazyArgumentCount == 3)
    }
}
