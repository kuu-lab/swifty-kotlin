@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func kClassObjectInstancePropagatesInitializationFailure() throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.KClass
            object Broken { init { throw IllegalStateException("init failed") } }
            fun main() {
                val k: KClass<*> = Broken::class
                try {
                    k.objectInstance
                    println("unexpected")
                } catch (e: IllegalStateException) {
                    println(e.message)
                }
            }
            """,
            expectedOutput: "init failed\n",
            moduleName: "KUU1315ObjectInitFailure",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test func kClassImportedObjectInstance() throws {
        try withCompiledLibrary(source: """
            package reflectionLib
            var initialized = 0
            object Obj {
                init { initialized += 1 }
                val value = 42
            }
            class Owner { companion object { val value = 7 } }
            sealed class Root
            class Child : Root()
            """, moduleName: "KClassSingletonLibrary") { library in
            try withTemporaryFile(contents: """
                import kotlin.reflect.KClass
                import reflectionLib.*
                fun main() {
                    val k: KClass<*> = Obj::class
                    println(initialized)
                    println(k.objectInstance === Obj)
                    println(initialized)
                    println(Obj::class.objectInstance?.value)
                    println(Owner.Companion::class.objectInstance === Owner.Companion)
                    println(Owner.Companion::class.objectInstance?.value)
                    println(Root::class.sealedSubclasses.contains(Child::class))
                }
                """) { source in
                let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: output) }
                let options = CompilerOptions(
                    moduleName: "KClassSingletonConsumer", inputs: [source], outputPath: output,
                    emit: .executable, searchPaths: [library], target: defaultTargetTriple()
                )
                try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0)
                #expect(result.stdout == "0\ntrue\n1\n42\ntrue\n7\ntrue\n")
            }
        }
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testKClassFullCastsOriginalReproducer() throws {
        try compileAndRunKotlin(
            try diffCaseSource("stdlib_kotlin_reflect_KClass_n.kt", file: #filePath),
            expectedOutput: "hello\n7\ngeneric\nnull\n3\nnull\nvia local\ntrue\ntrue\nnull\ncaught\n",
            moduleName: "KUU1975Original",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testKClassFullCastsExplicitAndAliasedImports() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kclass_reflect_full_cast_imports.kt", file: #filePath),
            expectedOutput: "5\n8\n5\n9\n3\nnull\nnull\nnull\nnull\nwrong:TypeCastException\nnull:TypeCastException\n",
            moduleName: "KUU1975Imports",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test(arguments: [true, false])
    func testKClassFullCastsSafeResultRemainsNullable(allowDefaultStdlibLibrary: Bool) throws {
        let source = """
        import kotlin.reflect.full.safeCast as safeCastFromFull
        fun invalid(): String = String::class.safeCastFromFull("hello")
        """
        try withTemporaryFile(contents: source) { path in
            let options = makeTestOptions(
                moduleName: "KUU1975NullableResult",
                inputs: [path],
                outputPath: path + ".out",
                emit: .executable,
                allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
            )
            let result = makeTestDriver().runForTesting(options: options)
            #expect(result.exitCode != 0)
            let errors = result.diagnostics.filter { $0.severity == .error }
            #expect(errors.count == 1)
            #expect(errors.first?.code == "KSWIFTK-TYPE-0001")
        }
    }
}
