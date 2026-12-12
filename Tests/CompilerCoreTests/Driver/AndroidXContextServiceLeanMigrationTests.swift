import Testing
@testable import CompilerCore

@Suite("AndroidX Context service Lean migration")
struct AndroidXContextServiceLeanMigrationTests {
    private let contextType = "Landroid/content/Context;"
    private let classType = "Ljava/lang/Class;"
    private let objectType = "Ljava/lang/Object;"

    private var entryDescriptor: String {
        "(\(contextType))\(objectType)"
    }

    private var compatDescriptor: String {
        "(\(contextType)\(classType))\(objectType)"
    }

    private func method(
        owner: String,
        name: String = "getSystemService",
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
        entryStatic: Bool = true,
        includeEntry: Bool = true,
        facadeStatus: Bool? = true,
        compatMethods: [JVMForeignMethod]? = nil
    ) -> (facade: JVMClassInfo, compat: JVMClassInfo) {
        let facadeOwner = JVMAndroidXContextService.facade
        var facadeMethods: [JVMForeignMethod] = [
            method(owner: facadeOwner, name: "unrelated", descriptor: "()V", isStatic: true)
        ]
        if includeEntry {
            facadeMethods.append(method(owner: facadeOwner, descriptor: entryDescriptor, isStatic: entryStatic))
        }
        let compatOwner = JVMAndroidXContextService.compat
        return (
            facade: classInfo(owner: facadeOwner, methods: facadeMethods, facade: facadeStatus),
            compat: classInfo(
                owner: compatOwner,
                methods: compatMethods ?? [method(owner: compatOwner, descriptor: compatDescriptor, isStatic: true)]
            )
        )
    }

    private func plan(
        facade: JVMClassInfo?,
        contextPresent: Bool = true,
        compat: JVMClassInfo?
    ) -> LeanAndroidXContextServicePlanner.ClasspathPlan {
        LeanAndroidXContextServicePlanner.classpathPlan(facade: facade, contextPresent: contextPresent, compat: compat)
    }

    private func indexWith(
        facade: JVMClassInfo?,
        contextPresent: Bool = true,
        compat: JVMClassInfo?
    ) -> JVMClasspathIndex {
        let index = JVMClasspathIndex()
        if let facade { index.classes[facade.name] = facade }
        if contextPresent {
            index.classes["android/content/Context"] = classInfo(owner: "android/content/Context", methods: [])
        }
        if let compat { index.classes[compat.name] = compat }
        return index
    }

    @Test("Facade entry identity preserves owner, name, descriptor, and static ABI")
    func entryIdentity() {
        #expect(JVMAndroidXContextService.isEntry(
            owner: JVMAndroidXContextService.facade,
            name: "getSystemService",
            descriptor: entryDescriptor
        ))
        #expect(!JVMAndroidXContextService.isEntry(
            owner: "androidx/core/content/OtherKt",
            name: "getSystemService",
            descriptor: entryDescriptor
        ))
        #expect(!JVMAndroidXContextService.isEntry(
            owner: JVMAndroidXContextService.facade,
            name: "getSystemService",
            descriptor: compatDescriptor
        ))

        let owner = JVMAndroidXContextService.facade
        #expect(JVMAndroidXContextService.isEntry(method(
            owner: owner, descriptor: entryDescriptor, isStatic: true
        )))
        #expect(!JVMAndroidXContextService.isEntry(method(
            owner: owner, descriptor: entryDescriptor, isStatic: false
        )))
    }

    @Test("Classpath selection skips wrong descriptors and invisible rows before the first exact match")
    func firstCompatibleSelection() {
        let compatOwner = JVMAndroidXContextService.compat
        let compatRows = [
            method(owner: compatOwner, descriptor: "(I)\(objectType)", isStatic: true),
            method(owner: compatOwner, descriptor: compatDescriptor, isStatic: false),
            method(owner: compatOwner, descriptor: compatDescriptor, isStatic: true, isProtected: true),
            method(owner: compatOwner, descriptor: compatDescriptor, isStatic: true),
            method(owner: compatOwner, descriptor: compatDescriptor, isStatic: true)
        ]
        let inputs = canonicalInputs(compatMethods: compatRows)
        let result = plan(facade: inputs.facade, compat: inputs.compat)
        #expect(result.compatible)
        #expect(result.rejection == .none)
        #expect(result.entryIndex == 1)
        #expect(result.methodIndex == 3)
        #expect(result.observations & 1 != 0)
        #expect(result.observations & 2 != 0)
        #expect(result.observations & 8 != 0)
        #expect(result.observations & 16 != 0)

        let index = indexWith(facade: inputs.facade, compat: inputs.compat)
        #expect(index.contextServiceMethod?.descriptor == compatDescriptor)
        #expect(index.contextServiceMethod?.isStatic == true)
        #expect(index.contextServiceMethod?.isProtected == false)
    }

    @Test("Facade metadata, static entry, Context presence, and ContextCompat presence reject distinctly")
    func classpathRejectionMatrix() {
        let inputs = canonicalInputs()
        #expect(plan(facade: nil, compat: inputs.compat).rejection == .incompleteFacade)

        let nonFacade = canonicalInputs(facadeStatus: false)
        #expect(plan(facade: nonFacade.facade, compat: nonFacade.compat).rejection == .incompleteFacade)

        let noEntry = canonicalInputs(includeEntry: false)
        #expect(plan(facade: noEntry.facade, compat: noEntry.compat).rejection == .missingEntry)

        let instanceEntry = canonicalInputs(entryStatic: false)
        #expect(plan(facade: instanceEntry.facade, compat: instanceEntry.compat).rejection == .missingEntry)

        #expect(plan(facade: inputs.facade, contextPresent: false, compat: inputs.compat).rejection == .missingContext)
        #expect(plan(facade: inputs.facade, compat: nil).rejection == .missingCompatClass)

        let noCompatMethod = canonicalInputs(compatMethods: [
            method(owner: JVMAndroidXContextService.compat, descriptor: "(I)\(objectType)", isStatic: true)
        ])
        #expect(plan(facade: noCompatMethod.facade, compat: noCompatMethod.compat).rejection == .missingCompatMethod)
    }

    @Test("Package-private exact rows keep the production visibility rule")
    func packagePrivateVisibilityObservation() {
        let rows = [method(
            owner: JVMAndroidXContextService.compat,
            descriptor: compatDescriptor,
            isStatic: true,
            isPackagePrivate: true
        )]
        let inputs = canonicalInputs(compatMethods: rows)
        let result = plan(facade: inputs.facade, compat: inputs.compat)
        #expect(result.compatible)
        #expect(result.methodIndex == 0)
        #expect(result.observations & 4 != 0)
    }

    @Test("Context overlay injection uses the Lean classpath decision and preserves the residual source")
    func overlayInjection() throws {
        let inputs = canonicalInputs()
        let index = indexWith(facade: inputs.facade, compat: inputs.compat)
        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: "ContextService",
                inputs: ["main.kt"],
                outputPath: "/tmp/context-service.jar",
                emit: .jvmJar,
                target: .hostDefault()
            ),
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        index.injectContextService(into: context)
        let file = try #require(index.contextServiceFile)
        #expect(context.sourceManager.path(of: file) == "<kswiftk-jvm-import>/androidx-context-service.kt")
        #expect(context.sourceManager.origin(of: file) == .residualStdlib)
        let source = String(decoding: context.sourceManager.contents(of: file), as: UTF8.self)
        #expect(source.contains("package androidx.core.content"))
        #expect(source.contains("inline fun <reified T : Any> android.content.Context.getSystemService(): T? = null"))

        let missingContext = indexWith(facade: inputs.facade, contextPresent: false, compat: inputs.compat)
        missingContext.injectContextService(into: context)
        #expect(missingContext.contextServiceFile == nil)
    }

    @Test("Lowering plan preserves receiver priority and the two-argument expression-typed call shape")
    func loweringCallPlan() {
        let provided = LeanAndroidXContextServicePlanner.callPlan(
            hasProvidedValue: true,
            hasReceiverExpression: true,
            hasImplicitExtension: true,
            hasReifiedType: true
        )
        #expect(provided.apply)
        #expect(provided.error == .none)
        #expect(provided.receiverSource == .providedValue)
        #expect(provided.argumentCount == 2)
        #expect(provided.receiverFirst)
        #expect(provided.classTokenSecond)
        #expect(provided.usesExpressionType)

        let expression = LeanAndroidXContextServicePlanner.callPlan(
            hasProvidedValue: false,
            hasReceiverExpression: true,
            hasImplicitExtension: true,
            hasReifiedType: true
        )
        #expect(expression.receiverSource == .expression)

        let implicit = LeanAndroidXContextServicePlanner.callPlan(
            hasProvidedValue: false,
            hasReceiverExpression: false,
            hasImplicitExtension: true,
            hasReifiedType: true
        )
        #expect(implicit.receiverSource == .implicitExtension)
    }

    @Test("Lowering errors keep receiver diagnosis before reified-type diagnosis")
    func loweringErrorOrder() {
        let missingBoth = LeanAndroidXContextServicePlanner.callPlan(
            hasProvidedValue: false,
            hasReceiverExpression: false,
            hasImplicitExtension: false,
            hasReifiedType: false
        )
        #expect(!missingBoth.apply)
        #expect(missingBoth.error == .missingReceiver)
        #expect(missingBoth.receiverSource == .none)

        let missingType = LeanAndroidXContextServicePlanner.callPlan(
            hasProvidedValue: false,
            hasReceiverExpression: true,
            hasImplicitExtension: false,
            hasReifiedType: false
        )
        #expect(!missingType.apply)
        #expect(missingType.error == .missingReifiedType)
        #expect(missingType.receiverSource == .expression)
    }
}
