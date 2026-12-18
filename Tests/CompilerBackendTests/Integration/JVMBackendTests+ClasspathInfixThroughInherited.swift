#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedInfixMemberKeepsOwnerTypeParameter() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Provided<T>(val value: T)
            class Local<T> {
                infix fun provides(value: T): Provided<T> = Provided(value)
                fun providePlain(value: String): String = value
            }
            fun local(): Local<String> = Local()
            fun read(value: Provided<String>): String = value.value
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            fun main() { println(read(local() provides "DroidKaigi")) }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "DroidKaigi\n")

            let rejected = """
            import fixture.local
            fun reject() { local() providePlain "DroidKaigi" }
            """
            let (_, rejectExit, errors) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath)
            #expect(rejectExit == 1)
            #expect(errors.filter { $0.severity == .error }.map(\.code) == ["KSWIFTK-SEMA-0307"])
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedInheritedClassifierShadowsDefaultImportInReturnType() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            abstract class Parent {
                class Result(val text: String)
                abstract fun work(): Result
            }
            abstract class Worker : Parent()
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Worker
            class Task : Worker() {
                override fun work(): Result = Result("worker")
                fun standard(): kotlin.Result<String> = kotlin.Result.success("standard")
            }
            fun main() {
                println(Task().work().text)
                println(Task().standard().getOrThrow())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "worker\nstandard\n")
        }
    }
}
#endif
