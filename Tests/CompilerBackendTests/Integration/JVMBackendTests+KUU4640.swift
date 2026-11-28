#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [
        "import kotlin.reflect.full.*",
        "import kotlin.reflect.full.isSubclassOf\nimport kotlin.reflect.full.isSuperclassOf",
        "import kotlin.reflect.full.isSubclassOf as derivesFrom\nimport kotlin.reflect.full.isSuperclassOf as ancestorOf",
    ])
    func kuu4640JVMReflectionHierarchyPredicatesResolveAndRun(imports: String) throws {
        try withWorkspace { root in
            let subclassName = imports.contains(" as derivesFrom") ? "derivesFrom" : "isSubclassOf"
            let superclassName = imports.contains(" as ancestorOf") ? "ancestorOf" : "isSuperclassOf"
            let source = """
            \(imports)
            open class Animal
            class Dog : Animal()

            fun main() {
                println(Dog::class.\(subclassName)(Animal::class))
                println(Animal::class.\(subclassName)(Dog::class))
                println(Animal::class.\(superclassName)(Dog::class))
                println(Int::class.\(subclassName)(Any::class))
                println(Int::class.\(subclassName)(Number::class))
                println(Any::class.\(superclassName)(Int::class))
                println(Number::class.\(superclassName)(Int::class))
                val boxedIntValue: Any = 1
                val boxedInt = boxedIntValue::class
                println(Int::class.\(subclassName)(boxedInt))
                println(boxedInt.\(superclassName)(Int::class))
                val stringArray = arrayOf("dog")::class
                val anyArray = arrayOf<Any>(Any())::class
                println(stringArray.\(subclassName)(anyArray))
                println(anyArray.\(superclassName)(stringArray))
                println(stringArray.\(subclassName)(Any::class))
                println(stringArray.\(subclassName)(stringArray))
            }
            """
            let compilation = try compile(source, root: root, mode: .jvmJar)
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")
            let app = root.appendingPathComponent("hello.jar").path
            let expected = "true\nfalse\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\nfalse\nfalse\ntrue\ntrue\n"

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

    @Test
    func kuu4640JVMReflectionAliasesAndCallableReferencesResolve() throws {
        try withWorkspace { root in
            let source = """
            import kotlin.reflect.KClass
            import kotlin.reflect.full.isSubclassOf as derivesFrom
            import kotlin.reflect.full.isSuperclassOf as ancestorOf

            open class Animal
            class Dog : Animal()

            fun main() {
                val subclass: (KClass<*>) -> Boolean = Dog::class::derivesFrom
                val superclass: (KClass<*>) -> Boolean = Animal::class::ancestorOf
                println(subclass(Animal::class))
                println(superclass(Dog::class))
            }
            """
            let compilation = try compile(source, root: root, mode: .jvmJar)
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")
            let app = root.appendingPathComponent("hello.jar").path
            let expected = "true\ntrue\n"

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

    @Test
    func kuu4640OfficialKotlinConsumerLinksToBundledHierarchyPredicates() throws {
        let ownStdlib = try ownStdlibLibrary()
        let officialRuntime = try m11Runtime()
        try withWorkspace { root in
            let source = """
            import kotlin.reflect.full.isSubclassOf
            import kotlin.reflect.full.isSuperclassOf

            fun main() {
                println(Int::class.isSubclassOf(Any::class))
                println(Number::class.isSuperclassOf(Int::class))
            }
            """
            try source.write(to: root.appendingPathComponent("OfficialConsumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", [
                "-cp", officialRuntime,
                "OfficialConsumer.kt", "-d", "official.jar",
            ], root: root)
            #expect(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java([
                "-cp", root.appendingPathComponent("official.jar").path + ":" + ownStdlib.path,
                "OfficialConsumerKt",
            ])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "true\ntrue\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
