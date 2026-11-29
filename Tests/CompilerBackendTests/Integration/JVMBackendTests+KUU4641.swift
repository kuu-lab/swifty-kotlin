#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kuu4641JVMReflectionSupertypesResolveAndRun() throws {
        try withWorkspace { root in
            let source = """
            import kotlin.reflect.full.*

            open class Animal
            class Dog : Animal()
            open class Box<T>
            class StringBox : Box<String>()

            fun main() {
                println(Dog::class.superclasses.map { it.simpleName })
                println(Dog::class.supertypes.map { it.toString() })
                println(StringBox::class.supertypes.map { it.toString() })
            }
            """
            let compilation = try compile(source, root: root, mode: .jvmJar)
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")
            let app = root.appendingPathComponent("hello.jar").path
            let expected = "[Animal]\n[Animal]\n[Box<kotlin.String>]\n"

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
