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
            let expected = "true\nfalse\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\nfalse\nfalse\ntrue\ntrue\n"
            let app = root.appendingPathComponent("hello.jar").path
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmJar, runtimeClasspath: m11Runtime().components(separatedBy: ":"), useJarLauncher: false)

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
            let expected = "true\ntrue\n"
            let app = root.appendingPathComponent("hello.jar").path
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmJar, runtimeClasspath: m11Runtime().components(separatedBy: ":"), useJarLauncher: false)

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

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func accessorlessJvmFieldsUseDeclaredReflectionFields(mode: EmitMode) throws {
        let source = """
        class Holder {
            @JvmField var actual: Int = 3
            @JvmField val fixed: Int = 4
            var ordinary: Int = 5
            var custom: Int
                get() = ordinary + 1
                set(value) { ordinary = value - 1 }
        }
        object Obj { @JvmField var mutable: Int = 7 }
        class Outer { companion object { @JvmField var exposed: Int = 8 } }
        interface Face { companion object { @JvmField val fixed: Int = 13 } }
        class PrivateControl {
            private var secret: Int = 6
            val publicValue: Int get() = secret
            @JvmField val fixed: Int = 4
            @JvmField var nullable: String? = "before"
        }
        """
        let collision = """
        class Collision {
            @JvmField var x: Int = 1
            fun getX(): Int = 42
            fun setX(value: Int) { println(value + 100) }
        }
        """
        let probe = #"""
        import kotlin.jvm.internal.*;
        public class ReflectionProbe {
            public static void main(String[] args) throws Exception {
                Class<?> holderClass = Class.forName("Holder");
                Object holder = holderClass.getDeclaredConstructor().newInstance();
                MutablePropertyReference0Impl bound = new MutablePropertyReference0Impl(holder, holderClass, "actual", "getActual()I", 0);
                MutablePropertyReference1Impl unbound = new MutablePropertyReference1Impl(holderClass, "actual", "getActual()I", 0);
                System.out.println(bound.get());
                bound.set(9);
                System.out.println(unbound.get(holder));
                unbound.set(holder, 10);
                System.out.println(unbound.get(holder));
                System.out.println(unbound.getParameters().size());
                PropertyReference1Impl fixed = new PropertyReference1Impl(holderClass, "fixed", "getFixed()I", 0);
                System.out.println(fixed.get(holder));
                System.out.println(fixed.getParameters().size());
                try {
                    new MutablePropertyReference1Impl(holderClass, "fixed", "getFixed()I", 0).set(holder, 100);
                    throw new AssertionError("final field modified");
                } catch (Exception expected) {
                    System.out.println(fixed.get(holder));
                }
                MutablePropertyReference0Impl custom = new MutablePropertyReference0Impl(holder, holderClass, "custom", "getCustom()I", 0);
                custom.set(20);
                System.out.println(custom.get());
                System.out.println(holderClass.getMethod("getOrdinary").invoke(holder));
                Class<?> objectClass = Class.forName("Obj");
                Object object = objectClass.getField("INSTANCE").get(null);
                MutablePropertyReference0Impl objectRef = new MutablePropertyReference0Impl(object, objectClass, "mutable", "getMutable()I", 0);
                objectRef.set(11);
                System.out.println(objectRef.get());
                Class<?> companionClass = Class.forName("Outer$Companion");
                Object companion = Class.forName("Outer").getField("Companion").get(null);
                MutablePropertyReference0Impl companionRef = new MutablePropertyReference0Impl(companion, companionClass, "exposed", "getExposed()I", 0);
                companionRef.set(12);
                System.out.println(companionRef.get());
                Class<?> faceClass = Class.forName("Face$Companion");
                Object face = Class.forName("Face").getField("Companion").get(null);
                PropertyReference0Impl faceRef = new PropertyReference0Impl(face, faceClass, "fixed", "getFixed()I", 0);
                System.out.println(faceRef.get());
                Class<?> collisionClass = Class.forName("Collision");
                Object c = collisionClass.getDeclaredConstructor().newInstance();
                MutablePropertyReference0Impl collisionRef = new MutablePropertyReference0Impl(c, collisionClass, "x", "getX()I", 0);
                System.out.println(collisionRef.get());
                collisionRef.set(5);
                System.out.println(collisionRef.get());
                System.out.println(collisionClass.getField("x").get(c));
                System.out.println(collisionClass.getMethod("getX").invoke(c));
                Class<?> controlClass = Class.forName("PrivateControl");
                Object control = controlClass.getDeclaredConstructor().newInstance();
                MutablePropertyReference1Impl hidden = new MutablePropertyReference1Impl(controlClass, "secret", "getSecret()I", 0);
                try {
                    hidden.set(control, 99);
                    throw new AssertionError("private field modified");
                } catch (Exception expected) {
                    System.out.println("hidden rejected");
                }
                System.out.println(controlClass.getMethod("getPublicValue").invoke(control));
                MutablePropertyReference1Impl frozen = new MutablePropertyReference1Impl(controlClass, "fixed", "getFixed()I", 0);
                try {
                    frozen.set(control, 100);
                    throw new AssertionError("final field modified");
                } catch (Exception expected) {
                    System.out.println("fixed rejected");
                }
                System.out.println(controlClass.getField("fixed").get(control));
                MutablePropertyReference1Impl nullable = new MutablePropertyReference1Impl(controlClass, "nullable", "getNullable()Ljava/lang/String;", 0);
                nullable.set(control, null);
                System.out.println(nullable.get(control));
                nullable.set(control, "after");
                System.out.println(nullable.get(control));
                try {
                    nullable.get(new Object());
                    throw new AssertionError("unrelated receiver accepted");
                } catch (Exception expected) {
                    System.out.println("receiver rejected");
                }
            }
        }
        """#
        let expected = "3\n9\n10\n1\n4\n1\n4\n20\n19\n11\n12\n13\n1\n5\n5\n42\nhidden rejected\n6\nfixed rejected\n4\nnull\nafter\nreceiver rejected\n"
        let official = try m11Runtime()
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: mode, classpath: official.components(separatedBy: ":"))
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let reference = root.appendingPathComponent(mode == .jvmJar ? "reference.jar" : "reference-classes").path
            try collision.write(to: root.appendingPathComponent("Collision.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-cp", official, "hello.kt", "-d", reference], root: root)
            _ = try jvmTool("kotlinc", ["-cp", official, "Collision.kt", "-d", "collision.jar"], root: root)
            try probe.write(to: root.appendingPathComponent("ReflectionProbe.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", official, "ReflectionProbe.java"], root: root)
            let collisionArtifact = root.appendingPathComponent("collision.jar").path
            for (provider, runtime) in [(reference, official), (reference, own.path), (artifact, official), (artifact, own.path)] {
                let execution = try java(["-cp", [root.path, provider, collisionArtifact, runtime].joined(separator: ":"), "ReflectionProbe"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == expected)
                #expect(execution.stderr.isEmpty)
            }
        }
    }

}
#endif
