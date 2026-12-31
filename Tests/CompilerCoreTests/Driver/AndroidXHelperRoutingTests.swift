import Testing
@testable import CompilerCore

@Suite("AndroidX activity viewModels")
struct AndroidXActivityViewModelTests {
    private let activityType = "Landroidx/activity/ComponentActivity;"
    private let functionType = "Lkotlin/jvm/functions/Function0;"
    private let lazyType = "Lkotlin/Lazy;"

    private var entryDescriptor: String {
        "(\(activityType)\(functionType))\(lazyType)"
    }

    @Test("Facade entry identity preserves owner, name, and exact descriptor")
    func entryIdentity() {
        typealias ViewModel = JVMAndroidXActivityViewModel
        #expect(ViewModel.isEntry(owner: ViewModel.facade, name: "viewModels", descriptor: entryDescriptor))
        #expect(!ViewModel.isEntry(owner: "androidx/activity/OtherKt", name: "viewModels", descriptor: entryDescriptor))
        #expect(!ViewModel.isEntry(owner: ViewModel.facade, name: "viewModel", descriptor: entryDescriptor))
        #expect(!ViewModel.isEntry(owner: ViewModel.facade, name: "viewModels", descriptor: "(\(activityType))\(lazyType)"))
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
                target: .hostDefault(),
                includeStdlib: false
            ),
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        AndroidXLifecyclePlugin().injectSyntheticJVMDeclarations(
            JVMPluginSyntheticDeclarationContext(classpath: index, sourceManager: context.sourceManager)
        )
        #expect(index.pluginFile(for: AndroidXLifecyclePlugin.syntheticFileKey) == nil)
    }

}

@Suite("AndroidX Context service")
struct AndroidXContextServiceTests {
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
        var facade = classInfo(owner: facadeOwner, methods: facadeMethods, facade: facadeStatus)
        facade.hasKotlinMetadata = true
        return (
            facade: facade,
            compat: classInfo(
                owner: compatOwner,
                methods: compatMethods ?? [method(owner: compatOwner, descriptor: compatDescriptor, isStatic: true)]
            )
        )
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
                target: .hostDefault(),
                includeStdlib: false
            ),
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        AndroidXContextServicePlugin().injectSyntheticJVMDeclarations(
            JVMPluginSyntheticDeclarationContext(classpath: index, sourceManager: context.sourceManager)
        )
        let file = try #require(index.pluginFile(for: AndroidXContextServicePlugin.syntheticFileKey))
        #expect(context.sourceManager.path(of: file) == "<kswiftk-jvm-import>/androidx-context-service.kt")
        #expect(context.sourceManager.origin(of: file) == .residualStdlib)
        let source = String(decoding: context.sourceManager.contents(of: file), as: UTF8.self)
        #expect(source.contains("package androidx.core.content"))
        #expect(source.contains("inline fun <reified T : Any> android.content.Context.getSystemService(): T? = null"))

        var metadataMissing = inputs.facade
        metadataMissing.hasKotlinMetadata = false
        let nonKotlinFacade = indexWith(facade: metadataMissing, compat: inputs.compat)
        AndroidXContextServicePlugin().injectSyntheticJVMDeclarations(
            JVMPluginSyntheticDeclarationContext(classpath: nonKotlinFacade, sourceManager: context.sourceManager)
        )
        #expect(nonKotlinFacade.pluginFile(for: AndroidXContextServicePlugin.syntheticFileKey) == nil)

        let missingContext = indexWith(facade: inputs.facade, contextPresent: false, compat: inputs.compat)
        AndroidXContextServicePlugin().injectSyntheticJVMDeclarations(
            JVMPluginSyntheticDeclarationContext(classpath: missingContext, sourceManager: context.sourceManager)
        )
        #expect(missingContext.pluginFile(for: AndroidXContextServicePlugin.syntheticFileKey) == nil)
    }

}

#if canImport(Testing)
import Testing
@testable import CompilerCore

extension AndroidXContextServiceTests {
    @Test
    func sharedScanEncodingKeepsExactWireBytes() {
        func word(_ value: UInt64) -> [UInt8] {
            var littleEndian = value.littleEndian
            return withUnsafeBytes(of: &littleEndian) { Array($0) }
        }
        func string(_ value: String) -> [UInt8] {
            word(UInt64(value.utf8.count)) + Array(value.utf8)
        }

        var bytes: [UInt8] = []
        JVMClasspathScanEncoding.appendU64(&bytes, 0x0102_0304_0506_0708)
        JVMClasspathScanEncoding.appendString(&bytes, "é🧪")
        #expect(bytes == [8, 7, 6, 5, 4, 3, 2, 1] + string("é🧪"))

        let owner = "actual/Owner"
        let methods = (0 ..< 8).map { flags in
            JVMForeignMethod(
                owner: owner, name: "mé\(flags)", descriptor: "()V",
                parameters: [], result: .unit, isStatic: flags & 1 != 0,
                isInterface: false, isAbstract: false,
                isProtected: flags & 2 != 0, isPackagePrivate: flags & 4 != 0
            )
        }
        var missing: [UInt8] = []
        JVMClasspathScanEncoding.appendClassInput(&missing, expectedOwner: "missing/Owner", info: nil)
        #expect(missing == word(0) + word(0) + string("missing/Owner") + word(0))
        for (facade, status) in [(nil as Bool?, UInt64(1)), (false, 2), (true, 3)] {
            let info = JVMClassInfo(
                name: owner, flags: 0, superclass: nil, interfaces: [],
                methods: methods, genericSignature: nil, isKotlinFileFacade: facade
            )
            var actual: [UInt8] = []
            JVMClasspathScanEncoding.appendClassInput(&actual, expectedOwner: "ignored/Owner", info: info)
            var expected = word(1) + word(status) + string(owner) + word(8)
            for flags in 0 ..< 8 {
                expected += string("mé\(flags)") + string("()V") + word(UInt64(flags))
            }
            #expect(actual == expected)
        }
        #expect(JVMClasspathScanEncoding.decodeIndex(0) == nil)
        #expect(JVMClasspathScanEncoding.decodeIndex(1) == 0)
        #expect(JVMClasspathScanEncoding.decodeIndex(8) == 7)
        #expect(JVMClasspathScanEncoding.decodeIndex(UInt64(Int.max)) == Int.max - 1)
        #expect(JVMClasspathScanEncoding.decodeIndex(UInt64(Int.max) + 1) == nil)
        #expect(JVMClasspathScanEncoding.decodeIndex(UInt64.max) == nil)
    }
}
#endif
