#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [
        "import kotlin.reflect.full.*",
        "import kotlin.reflect.full.isSubclassOf\nimport kotlin.reflect.full.isSuperclassOf",
    ])
    func kuu4640JVMReflectionHierarchyPredicatesResolveAndRun(imports: String) throws {
        try withWorkspace { root in
            let source = """
            \(imports)
            open class Animal
            class Dog : Animal()

            fun main() {
                println(Dog::class.isSubclassOf(Animal::class))
                println(Animal::class.isSubclassOf(Dog::class))
                println(Animal::class.isSuperclassOf(Dog::class))
            }
            """
            let compilation = try compile(source, root: root, mode: .jvmJar)
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")
            let app = root.appendingPathComponent("hello.jar").path
            let expected = "true\nfalse\ntrue\n"

            let official = try java(["-cp", app + ":" + (try m11Runtime()), "HelloKt"])
            #expect(official.exitCode == 0, "\(official.stderr)")
            #expect(official.stdout == expected)
            #expect(official.stderr.isEmpty)

            let ownStdlib = try ownStdlibLibrary()
            let own = try java(["-cp", app + ":" + ownStdlib.path, "HelloKt"])
            #expect(own.exitCode == 0, "\(own.stderr)")
            #expect(own.stdout == expected)
            #expect(own.stderr.isEmpty)
        }
    }
}
#endif
