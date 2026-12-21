import Testing
@testable import CompilerCore

@Suite("AndroidX activity viewModels Lean migration")
struct AndroidXActivityViewModelLeanMigrationTests {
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
        index.injectActivityViewModel(into: context)
        #expect(index.activityViewModelFile == nil)
    }

}
