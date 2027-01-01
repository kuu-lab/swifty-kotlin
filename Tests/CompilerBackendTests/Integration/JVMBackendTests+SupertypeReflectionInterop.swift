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
            import kotlin.reflect.full.superclasses as field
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
            class PlainFunctionBox : Box<(String) -> Int>()
            class ReceiverFunctionBox : Box<String.() -> Int>()
            class Counter {
                val count: Int = 7
                    get() = field
            }
            open class Base<T>
            class Child<T> : Base<T>()

            fun childSupertype(): kotlin.reflect.KType = Child::class.supertypes.single()
            fun plainFunctionSupertype(): kotlin.reflect.KType = PlainFunctionBox::class.supertypes.single()
            fun receiverFunctionSupertype(): kotlin.reflect.KType = ReceiverFunctionBox::class.supertypes.single()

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
                println(Counter().count)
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
            7
            """ + "\n"

            try """
            import java.lang.reflect.Method;
            import java.util.List;
            import java.util.HashSet;
            import java.util.Set;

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
                    Object plain = Class.forName("HelloKt").getMethod("plainFunctionSupertype").invoke(null);
                    Object receiver = Class.forName("HelloKt").getMethod("receiverFunctionSupertype").invoke(null);
                    System.out.println(plain.equals(receiver));
                    System.out.println(receiver.equals(plain));
                    System.out.println(plain.hashCode() == receiver.hashCode());
                    Set<Object> set = new HashSet<>();
                    set.add(plain);
                    System.out.println(set.contains(receiver));
                    Object companion = projectionType.getField("Companion").get(null);
                    Method starGetter = companion.getClass().getMethod("getSTAR");
                    Object star = starGetter.invoke(companion);
                    Object invariant = projectionType.getMethod("invariant", kType).invoke(null, argumentType);
                    Object contra = projectionType.getMethod("contravariant", kType).invoke(null, argumentType);
                    Object covariant = projectionType.getMethod("covariant", kType).invoke(null, argumentType);
                    System.out.println(star.toString().equals("*"));
                    System.out.println(invariant.toString().equals(argumentType.toString()));
                    System.out.println(contra.toString().equals("in " + argumentType));
                    System.out.println(covariant.toString().equals("out " + argumentType));
                    System.out.println(star == starGetter.invoke(companion));
                    Class<?> varianceType = Class.forName("kotlin.reflect.KVariance");
                    Object variance = projectionType.getMethod("getVariance").invoke(covariant);
                    Object copy = projectionType.getMethod("copy", varianceType, kType)
                        .invoke(covariant, variance, argumentType);
                    System.out.println(copy != covariant && copy.equals(covariant)
                        && copy.hashCode() == covariant.hashCode()
                        && !copy.equals(invariant));
                    for (Object[] invalid : new Object[][]{{null, argumentType}, {variance, null}}) {
                        try {
                            projectionType.getConstructor(varianceType, kType).newInstance(invalid);
                            System.out.println(false);
                        } catch (java.lang.reflect.InvocationTargetException e) {
                            System.out.println(e.getCause() instanceof IllegalArgumentException);
                        }
                    }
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
            #expect(officialProbe.stdout == String(repeating: "true\n", count: 15))
            let ownProbe = try java(["-cp", probeClasses.path + ":" + app + ":" + ownStdlib.path, "ReflectionProbe"])
            #expect(ownProbe.exitCode == 0, "\(ownProbe.stderr)")
            #expect(ownProbe.stdout == officialProbe.stdout)
        }
    }
}

extension JVMBackendTests {
    @Test
    func kuu4641JavaGenericSupertypesMatchKotlinReflection() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public interface Items<T> extends java.util.List<T> {}
            """.write(to: root.appendingPathComponent("Items.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public final class Strings extends java.util.AbstractList<String> implements Items<String> {
                public int size() { return 1; }
                public String get(int index) { return "ok"; }
            }
            """.write(to: root.appendingPathComponent("Strings.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public class Base<T> {}
            """.write(to: root.appendingPathComponent("Base.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public final class NestedChild extends Base<java.util.List<? extends java.util.List<String>>> {}
            """.write(to: root.appendingPathComponent("NestedChild.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public final class VariableChild<T extends java.util.List<String>> extends Base<java.util.List<? extends T>> {}
            """.write(to: root.appendingPathComponent("VariableChild.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes")
            try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes.path, "Items.java", "Strings.java", "Base.java", "NestedChild.java", "VariableChild.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")

            let source = """
            import fixture.Items
            import fixture.NestedChild
            import fixture.Strings
            import fixture.VariableChild
            import kotlin.reflect.KClass

            fun main() {
                println(Strings::class.supertypes.map { it.toString() })
                println(Items::class.supertypes.map { it.toString() })
                println(NestedChild::class.supertypes.single())
                println(VariableChild::class.supertypes.single())
            }
            """
            let compilation = try compile(source, root: root, mode: .jvmJar, classpath: [classes.path])
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")
            let app = root.appendingPathComponent("hello.jar").path
            let classpath = app + ":" + classes.path
            let official = try java(["-cp", classpath + ":" + (try m11Runtime()), "HelloKt"])
            #expect(official.exitCode == 0, "\(official.stderr)")
            #expect(official.stdout.contains("String"))
            #expect(official.stdout.contains("T"))
            #expect(official.stdout.contains("kotlin.Any"))

            let ownStdlib = try ownStdlibLibrary()
            let own = try java(["-cp", classpath + ":" + ownStdlib.path, "HelloKt"])
            #expect(own.exitCode == 0, "\(own.stderr)")
            func normalized(_ output: String) -> String {
                output.replacingOccurrences(of: "!", with: "")
                    .replacingOccurrences(of: "kotlin.collections.(Mutable)List", with: "kotlin.collections.List")
                    .replacingOccurrences(of: "kotlin.collections.MutableList", with: "kotlin.collections.List")
            }
            #expect(normalized(own.stdout) == normalized(official.stdout))
            #expect(own.stderr.isEmpty)
        }
    }
}
#endif
