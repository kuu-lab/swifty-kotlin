#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func accessorDeclarationAnnotationsReachJvmMethodsAndJavaConsumers() throws {
        try withWorkspace { root in
            let source = """
            @Retention(AnnotationRetention.RUNTIME)
            @Target(AnnotationTarget.PROPERTY_GETTER)
            annotation class GetterMark(val value: String)
            @Retention(AnnotationRetention.RUNTIME)
            @Target(AnnotationTarget.PROPERTY_SETTER)
            annotation class SetterMark(val value: String)

            class Box {
                val value: Int @GetterMark("declaration-getter") get() = 42
                var mutable: Int = 1
                @SetterMark("declaration-setter") set(v) { field = v }
                @get:GetterMark("use-site-getter") val explicitGet: Int = 43
                @set:SetterMark("use-site-setter") var explicitSet: Int = 1
            }

            fun main() {
                val box = Box()
                println(box.value)
                box.mutable = 42
                println(box.mutable)
                println(box.explicitGet)
                box.explicitSet = 44
                println(box.explicitSet)
            }
            """
            try runM11(source, expected: "42\n42\n43\n44\n", mode: .jvmJar, root: root)

            let runtime = try m11Runtime()
            let jar = root.appendingPathComponent("hello.jar").path
            try """
            public class AccessorConsumer {
                public static void main(String[] args) throws Exception {
                    java.lang.reflect.Method getter = Box.class.getDeclaredMethod("getValue");
                    java.lang.reflect.Method setter = Box.class.getDeclaredMethod("setMutable", int.class);
                    System.out.println(getter.getAnnotation(GetterMark.class).value());
                    System.out.println(java.util.Arrays.stream(Box.class.getDeclaredFields())
                        .anyMatch(field -> field.isAnnotationPresent(GetterMark.class)));
                    System.out.println(setter.getAnnotation(SetterMark.class).value());
                    System.out.println(Box.class.getDeclaredMethod("getMutable").isAnnotationPresent(SetterMark.class));
                    System.out.println(Box.class.getDeclaredMethod("getExplicitGet").getAnnotation(GetterMark.class).value());
                    System.out.println(Box.class.getDeclaredMethod("setExplicitSet", int.class).getAnnotation(SetterMark.class).value());
                    boolean hasPropertyCarrier;
                    try {
                        Box.class.getDeclaredMethod("getValue$annotations");
                        hasPropertyCarrier = true;
                    } catch (NoSuchMethodException expected) {
                        hasPropertyCarrier = false;
                    }
                    System.out.println(hasPropertyCarrier);
                    Box box = new Box();
                    setter.invoke(box, 99);
                    System.out.println(box.getMutable());
                }
            }
            """.write(to: root.appendingPathComponent("AccessorConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar + ":" + runtime, "AccessorConsumer.java"], root: root)

            let candidateClasspath = root.path + ":" + jar + ":" + runtime
            let consumer = try java(["-cp", candidateClasspath, "AccessorConsumer"])
            #expect(consumer.stdout == "declaration-getter\nfalse\ndeclaration-setter\nfalse\nuse-site-getter\nuse-site-setter\nfalse\n99\n")
            #expect(consumer.stderr.isEmpty)

            let reference = root.appendingPathComponent("reference.jar").path
            let referenceClasspath = root.path + ":" + reference + ":" + runtime
            let referenceConsumer = try java(["-cp", referenceClasspath, "AccessorConsumer"])
            #expect(referenceConsumer.stdout == consumer.stdout)
            #expect(referenceConsumer.stderr.isEmpty)
        }
    }

    @Test
    func renamedAccessorsLinkFromSeparatelyCompiledKotlin() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let provider = """
            package fixture
            @get:JvmName("readValue")
            @set:JvmName("writeValue")
            var value: Int = 1
            @get:JvmName("readDoubled")
            val String.doubled: Int get() = length * 2
            val ordinary: Int get() = 9
            """
            let compilation = try compile(provider, root: root, mode: .jvmJar, inputName: "Provider.kt", classpath: runtime.components(separatedBy: ":"))
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")
            _ = try jvmTool("kotlinc", ["Provider.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            try """
            import fixture.*
            fun main() {
                println(value)
                value = 42
                println(value)
                println("abc".doubled)
                println(ordinary)
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)

            for library in ["hello.jar", "reference.jar"] {
                let providerJar = root.appendingPathComponent(library).path
                let consumerJar = root.appendingPathComponent(library + ".consumer.jar").path
                _ = try jvmTool("kotlinc", ["Consumer.kt", "-cp", providerJar + ":" + runtime, "-d", consumerJar], root: root)
                let result = try java(["-cp", consumerJar + ":" + providerJar + ":" + runtime, "ConsumerKt"])
                #expect(result.exitCode == 0)
                #expect(result.stderr.isEmpty)
                #expect(result.stdout == "1\n42\n6\n9\n")
            }
        }
    }

    @Test
    func accessorDeclarationAnnotationsUseAccessorTargetValidation() throws {
        try withWorkspace { root in
            let result = try compile("""
            @Target(AnnotationTarget.FUNCTION)
            annotation class FunctionOnly
            class Box {
                val value: Int @FunctionOnly get() = 42
            }
            """, root: root, mode: .jvmJar)

            #expect(result.0 != 0)
            #expect(result.1.contains { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }, "\(result.1.map(\.message))")
            #expect(!result.1.contains { $0.code == "KSWIFTK-JVM-0001" }, "\(result.1.map(\.message))")
        }
    }

    @Test
    func extensionPropertyAnnotationCarriersRetainPhysicalReceivers() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let source = """
            @Retention(AnnotationRetention.RUNTIME)
            @Target(AnnotationTarget.PROPERTY)
            annotation class Mark(val label: String)
            @Mark("string") val String.counted: Int get() = length
            @Mark("long") val Long.counted: Int get() = 1
            @Mark("int") val Int.counted: Int get() = 2
            @Mark("top") val nonExtension = 1
            @JvmInline value class Meter(val distance: Int)
            @Mark("meter") val Meter.meterCounted: Int get() = distance
            class Box {
                @Mark("member") val String.counted: Int get() = length
                @Mark("ordinary") val ordinary = 1
            }
            @JvmInline value class M(val x: Int) {
                @Mark("member") val v: Int get() = x
                @Mark("ext") val String.w: Int get() = length
                @Mark("extval") val Meter.z: Int get() = distance
            }
            """
            let compiled = try compile(source, root: root, mode: .jvmJar, inputName: "Provider.kt", classpath: runtime.components(separatedBy: ":"))
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            _ = try jvmTool("kotlinc", ["Provider.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            try """
            public class CarrierConsumer {
                public static void main(String[] args) throws Exception {
                    java.util.List<String> rows = new java.util.ArrayList<>();
                    for (Class<?> c : new Class<?>[] { ProviderKt.class, Box.class, M.class }) {
                        for (java.lang.reflect.Method m : c.getDeclaredMethods()) {
                            if (!m.getName().endsWith("$annotations")) continue;
                            Mark mark = m.getAnnotation(Mark.class);
                            if (mark == null) throw new AssertionError(m);
                            String p = java.util.Arrays.stream(m.getParameterTypes()).map(Class::getName)
                                .collect(java.util.stream.Collectors.joining(","));
                            rows.add(c.getName() + ":" + m.getName() + ":" + p + ":" + mark.label() + ":" + m.isSynthetic());
                        }
                    }
                    java.util.Collections.sort(rows);
                    for (String row : rows) System.out.println(row);
                }
            }
            """.write(to: root.appendingPathComponent("CarrierConsumer.java"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar").path
            _ = try jvmTool("javac", ["-cp", reference + ":" + runtime, "CarrierConsumer.java"], root: root)
            let oracle = try java(["-cp", root.path + ":" + reference + ":" + runtime, "CarrierConsumer"])
            let candidate = try java(["-cp", root.path + ":" + root.appendingPathComponent("hello.jar").path + ":" + runtime, "CarrierConsumer"])
            #expect(oracle.exitCode == 0)
            #expect(candidate.exitCode == 0)
            #expect(oracle.stderr.isEmpty)
            #expect(candidate.stderr.isEmpty)
            #expect(oracle.stdout.split(separator: "\n").count == 10)
            #expect(candidate.stdout == oracle.stdout)
        }
    }

    @Test
    func bundledClassMappingGetterNamesLinkAgainstOfficialRuntime() throws {
        let runtime = try m11Runtime().components(separatedBy: ":")
        let source = """
            fun main() {
                println(arrayOf("x")::class.java.simpleName)
                println(String::class.java.simpleName)
                println(Int::class.java.name)
                println(String::class.java.kotlin.java.simpleName)
            }
            """
        for mode in [EmitMode.jvmClass, .jvmJar] {
            try withWorkspace { root in
                try assertJVMOutputInWorkspace(
                    source, root: root, expected: "String[]\nString\nint\nString\n",
                    mode: mode, runtimeClasspath: runtime, useJarLauncher: false,
                    javaOptions: ["-Xverify:all"]
                )
            }
        }
    }
}
#endif
