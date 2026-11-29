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
            import kotlin.reflect.full.superclasses as officialParents
            import kotlin.reflect.KClass
            import custom.superclasses
            import custom.customParentCount
            import custom.customReadCount
            import implicitprobe.standardParentCount

            open class Animal
            class Dog : Animal()
            interface Marker
            open class Box<T>
            class StringBox : Box<String>()
            open class Base<T>
            class Child<T> : Base<T>()

            fun childSupertype(): kotlin.reflect.KType = Child::class.supertypes.single()

            fun main() {
                println(Dog::class.officialParents.map { it.simpleName })
                println(Dog::class.supertypes.map { it.toString() })
                println(StringBox::class.supertypes.map { it.toString() })
                println(Marker::class.supertypes.map { it.toString() })
                println(Int::class.supertypes.map { it.toString() })
                println(Child::class.supertypes.single())
                println(childSupertype() == Child::class.supertypes.single())
                println(Dog::class.standardParentCount())
                println(Dog::class.superclasses.map { it.simpleName })
                println(Dog::class.customParentCount())
                println(customReadCount)
            }
            """
            let additionalSources = [
                ("CustomReflection.kt", """
                package custom
                import kotlin.reflect.KClass
                var customReadCount = 0
                val KClass<*>.superclasses: List<KClass<*>>
                    get() { customReadCount++; return listOf(String::class) }
                fun KClass<*>.customParentCount() = superclasses.size
                """),
                ("StandardImplicitReflection.kt", """
                package implicitprobe
                import kotlin.reflect.KClass
                import kotlin.reflect.full.*
                fun KClass<*>.standardParentCount() = superclasses.size
                """),
            ]
            let compilation = try compile(source, root: root, mode: .jvmJar, additionalSources: additionalSources)
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")
            let app = root.appendingPathComponent("hello.jar").path
            let expected = """
            [Animal]
            [Animal]
            [Box<kotlin.String>]
            [kotlin.Any]
            [kotlin.Number, kotlin.Comparable<kotlin.Int>, java.io.Serializable]
            Base<T>
            true
            1
            [String]
            1
            2
            """ + "\n"

            try """
            import java.lang.reflect.Method;
            import java.util.List;

            public final class ReflectionProbe {
                public static void main(String[] args) throws Exception {
                    Object type = Class.forName("HelloKt").getMethod("childSupertype").invoke(null);
                    Class<?> kType = Class.forName("kotlin.reflect.KType");
                    Object projection = ((List<?>) kType.getMethod("getArguments").invoke(type)).get(0);
                    Class<?> projectionType = Class.forName("kotlin.reflect.KTypeProjection");
                    Object argumentType = projectionType.getMethod("getType").invoke(projection);
                    Object classifier = kType.getMethod("getClassifier").invoke(argumentType);
                    System.out.println(Class.forName("kotlin.reflect.KTypeParameter").isInstance(classifier));
                    Object second = Class.forName("HelloKt").getMethod("childSupertype").invoke(null);
                    System.out.println(type.equals(second));
                    System.out.println(type.hashCode() == second.hashCode());
                }
            }
            """.write(to: root.appendingPathComponent("ReflectionProbe.java"), atomically: true, encoding: .utf8)
            let probeClasses = root.appendingPathComponent("probe-classes")
            try FileManager.default.createDirectory(at: probeClasses, withIntermediateDirectories: true)
            let probeCompilation = try jvmTool("javac", ["-d", probeClasses.path, "ReflectionProbe.java"], root: root)
            try #require(probeCompilation.exitCode == 0, "\(probeCompilation.stderr)")

            let official = try java(["-cp", app + ":" + (try m11Runtime()), "HelloKt"])
            #expect(official.exitCode == 0, "\(official.stderr)")
            #expect(official.stdout == expected)
            #expect(official.stderr.isEmpty)

            let ownStdlib = try ownStdlibLibrary()
            let own = try java(["-cp", app + ":" + ownStdlib.path, "HelloKt"])
            #expect(own.exitCode == 0, "\(own.stderr)")
            #expect(own.stdout == expected)
            #expect(own.stderr.isEmpty)

            let officialProbe = try java(["-cp", probeClasses.path + ":" + app + ":" + (try m11Runtime()), "ReflectionProbe"])
            #expect(officialProbe.exitCode == 0, "\(officialProbe.stderr)")
            #expect(officialProbe.stdout == "true\ntrue\ntrue\n")
            let ownProbe = try java(["-cp", probeClasses.path + ":" + app + ":" + ownStdlib.path, "ReflectionProbe"])
            #expect(ownProbe.exitCode == 0, "\(ownProbe.stderr)")
            #expect(ownProbe.stdout == officialProbe.stdout)
        }
    }
}
#endif
