@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct DelegatedKClassArgumentTests {
    private let provider = """
    package delegated
    import kotlin.reflect.KClass
    class K(d: KClass<String>) : KClass<String> by d
    """

    private func consumer(_ argument: String) -> String {
        """
        import delegated.K
        import kotlin.reflect.KClass
        fun take(k: KClass<\(argument)>) = "taken"
        fun probe(): String {
            val k: KClass<\(argument)> = K(String::class)
            return take(K(String::class))
        }
        """
    }

    private var mismatches: [ExpectedDiagnostic] {
        [
            .error("KSWIFTK-SEMA-0468", containing: "Initializer type mismatch"),
            .error("KSWIFTK-SEMA-0473", containing: "Argument type mismatch"),
        ]
    }

    @Test
    func constructedDelegateChecksTheDeclaredArgumentInSource() throws {
        _ = try semaContext(from: [provider, consumer("String")])
        _ = try semaContext(from: [provider, consumer("Int")], expecting: mismatches)
    }

    @Test
    func importedDelegateChecksTheSameInitializersAndCalls() throws {
        try withCompiledLibrary(
            source: provider, moduleName: "DelegateProvider", includeStdlib: false, allowDefaultStdlibLibrary: false
        ) { library in
            for argument in ["String", "Int"] {
                try withTemporaryFile(contents: consumer(argument)) { path in
                    let context = makeCompilationContext(
                        inputs: [path], searchPaths: [library], includeStdlib: false, allowDefaultStdlibLibrary: false
                    )
                    try runSema(context)
                    assertExpectedDiagnostics(argument == "String" ? [] : mismatches, in: context)
                }
            }
        }
    }
}
