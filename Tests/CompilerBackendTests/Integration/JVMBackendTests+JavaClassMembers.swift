#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func wideJavaBeanSetterLookupKeepsOverloadsAndInterfaceAccessors() throws {
        try withWorkspace { root in
            let box = """
            package dep;
            public class WideBox<T> implements WideContract {
                private T value;
                private String text = "initial";
                private int[] numbers = new int[0];
                public T getValue() { return value; }
                public void setValue(int decoy) { throw new AssertionError("wrong overload"); }
                public void setValue(T value) { this.value = value; }
                @Override public void setDisplay(String value) { text = value; }
                public String getText() { return text; }
                public void setText(int decoy) { throw new AssertionError("wrong overload"); }
                public void setText(String value) { text = value; }
                public int[] getNumbers() { return numbers; }
                public void setNumbers(int... values) { numbers = values; }
                public String getReadOnly() { return "read-only"; }
                public static void setReadOnly(int decoy) {}
            """ + (0..<24).map { """
                public int getP\($0)() { return \($0); }
                public void setP\($0)(int value) {}
                """ }.joined(separator: "\n") + "}"
            let contract = """
            package dep;
            public interface WideContract {
                default String getDisplay() { return "interface"; }
                void setDisplay(String value);
                default int getAmount() { return 5; }
                default void setAmount(int value) {}
            """ + (0..<12).map { "default int helper\($0)() { return \($0); }" }.joined(separator: "\n") + "}"
            try box.write(to: root.appendingPathComponent("WideBox.java"), atomically: true, encoding: .utf8)
            try contract.write(to: root.appendingPathComponent("WideContract.java"), atomically: true, encoding: .utf8)
            let dependencies = root.appendingPathComponent("deps")
            let javac = try jvmTool("javac", ["--release", "8", "-d", dependencies.path, "WideBox.java", "WideContract.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let jar = root.appendingPathComponent("deps.jar")
            let packed = try jvmTool("jar", ["cf", jar.path, "-C", dependencies.path, "."], root: root)
            try #require(packed.exitCode == 0, "\(packed.stderr)")
            let source = """
            import dep.WideBox
            import dep.WideContract
            fun main() {
                val box = WideBox<String>()
                box.value = "generic"
                box.text = "typed"
                box.setNumbers(3, 4)
                println(box.value)
                println(box.text)
                println(box.numbers[1])
                println(box.readOnly)
                println(box.p23)
                val contract: WideContract = box
                println(contract.display)
                contract.display = "via-interface"
                println(box.text)
                println(contract.amount)
            }
            """
            let runtime = try m11Runtime().components(separatedBy: ":")
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let artifact = mode == .jvmClass ? dependencies.path : jar.path
                try assertJVMOutputInWorkspace(source, root: root,
                    expected: "generic\ntyped\n4\nread-only\n23\ninterface\nvia-interface\n5\n",
                    mode: mode, classpath: [artifact] + runtime, javaOptions: ["-Xverify:all"])
            }
            let negative = """
            import dep.WideBox
            fun bad(box: WideBox<String>) {
                box.numbers = intArrayOf(1)
                box.readOnly = "bad"
            }
            """
            let rejected = try compile(negative, root: root, classpath: [jar.path] + runtime)
            #expect(rejected.0 == 1)
            #expect(rejected.1.filter { $0.severity == .error }.map(\.code) == ["KSWIFTK-SEMA-0014", "KSWIFTK-SEMA-0014"])
        }
    }

    private func javaMembersFixture(_ root: URL) throws -> URL {
        let sources: [String: String] = [
            "Constants": """
            public class Constants {
                public static final int VERTICAL = 1;
                public static final int HORIZONTAL = 0;
                public static final String LABEL = "static-label";
                public static final long BIG = 1234567890123L;
                public static final boolean ENABLED = true;
                public static final Boolean BOXED = Boolean.TRUE;
            }
            """,
            "Widget": """
            public class Widget {
                private String text = "";
                private int count;
                private boolean active;
                public String getText() { return text; }
                public void setText(String v) { text = v; }
                public int getCount() { return count; }
                public void setCount(int v) { count = v; }
                public boolean isReady() { return count > 0; }
                public boolean isActive() { return active; }
                public void setActive(boolean value) { active = value; }
            }
            """,
            "Outer": """
            public class Outer {
                public interface Callback { void onEvent(int value); }
                private Callback callback;
                public void setCallback(Callback c) { callback = c; }
                public void fire(int v) { if (callback != null) callback.onEvent(v); }
            }
            """,
            "Base": """
            public class Base {
                private int value;
                public int getValue() { return value; }
                public void setValue(int v) { value = v; }
            }
            """,
            "Derived": """
            public class Derived extends Base {
                @Override public int getValue() { return super.getValue() * 2; }
            }
            """,
        ]
        for (name, source) in sources {
            try ("package dep;\n" + source).write(to: root.appendingPathComponent(name + ".java"), atomically: true, encoding: .utf8)
        }
        _ = try jvmTool("javac", ["--release", "8", "-d", "deps"] + sources.keys.sorted().map { $0 + ".java" }, root: root)
        _ = try jvmTool("jar", ["cf", "deps.jar", "-C", "deps", "."], root: root)
        return root.appendingPathComponent("deps.jar")
    }

    @Test
    func javaStaticConstantsBeanPropertiesSAMAndInheritedAccessors() throws {
        try withWorkspace { root in
            let dependency = try javaMembersFixture(root)
            let index = try JVMClasspathIndex.load([dependency.path])
            #expect(index.classes["dep/Outer$Callback"] != nil)
            #expect(index.classes["dep/Constants"]?.fields.contains {
                $0.name == "VERTICAL" && $0.isStatic && $0.isFinal
            } == true)

            let source = """
            import dep.Constants
            import dep.Derived
            import dep.Outer
            import dep.Widget

            fun main() {
                println(Constants.VERTICAL)
                println(Constants.HORIZONTAL)
                println(Constants.LABEL)
                println(Constants.BIG)
                println(Constants.ENABLED)
                val configured: Boolean = Constants.BOXED
                println(configured)

                val w = Widget()
                w.text = "hi"
                println(w.text)
                w.count = 3
                println(w.count)
                println(w.isReady())
                println(w.isReady)
                w.isActive = true
                println(w.isActive)

                val o = Outer()
                var seen = -1
                o.setCallback { v -> seen = v }
                o.fire(42)
                println(seen)

                val d = Derived()
                d.value = 5
                println(d.value)
            }
            """
            let classpath = dependency.path
            try assertJVMOutputInWorkspace(source, root: root, expected: "1\n0\nstatic-label\n1234567890123\ntrue\ntrue\nhi\n3\ntrue\ntrue\ntrue\n42\n10\n", mode: .jvmClass, classpath: [classpath], runtimeClasspath: [dependency.path], useJarLauncher: false)
        }
    }

    @Test
    func javaInterfaceDefaultGetterDoesNotRequireOverride() throws {
        try withWorkspace { root in
            let javaSource = """
            package dep;
            public interface Typed {
                default String getTypeName() { return "typed"; }
            }
            """
            try javaSource.write(to: root.appendingPathComponent("Typed.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps", "Typed.java"], root: root)
            _ = try jvmTool("jar", ["cf", "deps.jar", "-C", "deps", "."], root: root)

            let source = """
            import dep.Typed
            class KotlinTyped : Typed
            fun main() {
                println(KotlinTyped().typeName)
            }
            """
            let classpath = root.appendingPathComponent("deps.jar").path
            try assertJVMOutputInWorkspace(source, root: root, expected: "typed\n", mode: .jvmClass, classpath: [classpath], useJarLauncher: false)
        }
    }

    @Test
    func javaIndirectInterfaceDefaultGetterUsesDirectSuperinterface() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            for (name, source) in [
                "A": """
                package dep;
                public interface A { default String getTypeName() { return "indirect"; } }
                """,
                "B": """
                package dep;
                public interface B extends A {}
                """,
            ] {
                try source.write(to: root.appendingPathComponent(name + ".java"), atomically: true, encoding: .utf8)
            }
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps", "A.java", "B.java"], root: root)
            _ = try jvmTool("jar", ["cf", "deps.jar", "-C", "deps", "."], root: root)

            let source = """
            import dep.B
            class KotlinB : B
            fun main() {
                println(KotlinB().typeName)
            }
            """
            let classpath = root.appendingPathComponent("deps.jar").path
            let result = try compile(source, root: root, mode: .jvmClass, classpath: [classpath])
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }
            let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path

            let implementation = try jvmTool("javap", ["-p", "-c", "-classpath", output + ":" + classpath, "KotlinB"], root: root).stdout
            #expect(implementation.contains("InterfaceMethod dep/B.getTypeName"))
            #expect(!implementation.contains("InterfaceMethod dep/A.getTypeName"))

            let run = try java(["-cp", output + ":" + classpath, "HelloKt"])
            #expect(run.stdout == "indirect\n")
            #expect(run.stderr.isEmpty)
        }
    }

    @Test
    func javaDefaultGetterWithAbstractSetterDoesNotEmitSetterForwarder() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            let javaSource = """
            package dep;
            public interface Typed {
                default String getTypeName() { return "typed"; }
                void setTypeName(String value);
            }
            """
            try javaSource.write(to: root.appendingPathComponent("Typed.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps", "Typed.java"], root: root)
            _ = try jvmTool("jar", ["cf", "deps.jar", "-C", "deps", "."], root: root)

            let source = """
            import dep.Typed
            abstract class AbsTyped : Typed
            class ImplTyped : Typed {
                private var value: String = "impl"
                override fun getTypeName(): String = value
                override fun setTypeName(value: String) { this.value = value }
            }
            fun main() {
                val impl = ImplTyped()
                impl.setTypeName("changed")
                println(impl.typeName)
                impl.typeName = "via-property"
                println(impl.getTypeName())
            }
            """
            let classpath = root.appendingPathComponent("deps.jar").path
            let result = try compile(source, root: root, mode: .jvmClass, classpath: [classpath])
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }
            let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path

            let abstractImplementation = try jvmTool("javap", ["-p", "-c", "-classpath", output + ":" + classpath, "AbsTyped"], root: root).stdout
            #expect(abstractImplementation.contains("InterfaceMethod dep/Typed.getTypeName"))
            #expect(!abstractImplementation.contains("InterfaceMethod dep/Typed.setTypeName"))

            let implementation = try jvmTool("javap", ["-p", "-classpath", output + ":" + classpath, "ImplTyped"], root: root).stdout
            #expect(implementation.contains("getTypeName()"))
            #expect(implementation.contains("setTypeName(java.lang.String)"))

            let run = try java(["-cp", output + ":" + classpath, "HelloKt"])
            #expect(run.stdout == "changed\nvia-property\n")
            #expect(run.stderr.isEmpty)
        }
    }

    @Test
    func javaKtNamedNominalClassRetainsItsInstanceContract() throws {
        try withWorkspace { root in
            try """
            package interop;
            public final class CounterKt {
                public int value;
                public CounterKt(int value) { this.value = value; }
                public int increment() { return ++value; }
                public static CounterKt create(int value) { return new CounterKt(value); }
            }
            """.write(to: root.appendingPathComponent("CounterKt.java"), atomically: true, encoding: .utf8)
            try """
            package interop;
            public class LegacyKt {
                public static int counter = 7;
                public static String decorate(String input) { return "["+input+"]"; }
            }
            """.write(to: root.appendingPathComponent("LegacyKt.java"), atomically: true, encoding: .utf8)
            try """
            package genuine
            fun metadataFunction(value: Int): String = "metadata:$value"
            """.write(to: root.appendingPathComponent("Actual.kt"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("deps")
            let javac = try jvmTool("javac", ["--release", "8", "-d", dependency.path, "CounterKt.java", "LegacyKt.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let kotlinc = try jvmTool("kotlinc", ["Actual.kt", "-d", dependency.path], root: root)
            try #require(kotlinc.exitCode == 0, "\(kotlinc.stderr)")
            let runtime = try m11Runtime()
            let source = """
            import interop.CounterKt
            import interop.LegacyKt
            import genuine.metadataFunction
            fun main() {
                val counter = CounterKt(10)
                println(counter.increment())
                counter.value = 41
                println(counter.increment())
                val second = CounterKt.create(7)
                println(second.increment())
                val utility = LegacyKt()
                println(utility != null)
                println(LegacyKt.counter)
                LegacyKt.counter = 9
                println(LegacyKt.counter)
                println(LegacyKt.decorate("java"))
                println(metadataFunction(13))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: [dependency.path, runtime], expected: "11\n42\n8\ntrue\n7\n9\n[java]\nmetadata:13\n", expectEmptyStderr: true)

            // A Java static method is not a package-level Kotlin extension
            // merely because its class name ends in Kt.
            let rejected = """
            import interop.decorate
            fun invalid() = "legacy".decorate()
            """
            let (_, failure, errors) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: [dependency.path, runtime])
            #expect(failure != 0)
            #expect(errors.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-UNRESOLVED-IMPORT" })
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func reflectionFieldOperationsUseOrdinaryJDKDeclarations(mode: EmitMode) throws {
        let source = """
        class Data {
            @JvmField var x: Int = 1
            @JvmField var text: String? = "before"
        }
        class Container { class Nested }
        fun main() {
            val cls = Data::class.java
            val data = Data()
            val number = cls.getDeclaredField("x")
            val text = cls.getDeclaredField("text")
            println(number.getType().name)
            println(text.getType().name)
            number.set(data, 7)
            text.set(data, null)
            println(data.x)
            println(data.text)
            text.set(data, "after")
            println(data.text)
            println(cls.getDeclaringClass() == null)
            println(Container.Nested::class.java.getDeclaringClass() == Container::class.java)
        }
        """
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: mode, classpath: runtime.components(separatedBy: ":"))
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let execution = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            let expected = "int\njava.lang.String\n7\nnull\nafter\ntrue\ntrue\n"
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == expected)
            #expect(execution.stderr.isEmpty)
            _ = try jvmTool("kotlinc", ["-cp", runtime, "hello.kt", "-d", "reference.jar"], root: root)
            let oracle = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(oracle.exitCode == 0)
            #expect(oracle.stdout == expected)
            #expect(oracle.stderr.isEmpty)
            let methods = try javap(["-c", "-p", "-classpath", artifact, "HelloKt"])
            try #require(methods.exitCode == 0)
            #expect(methods.stdout.contains("java/lang/reflect/Field.getType:()Ljava/lang/Class;"))
            #expect(methods.stdout.contains("java/lang/reflect/Field.set:(Ljava/lang/Object;Ljava/lang/Object;)V"))
            #expect(methods.stdout.contains("java/lang/Class.getDeclaringClass:()Ljava/lang/Class;"))
        }
    }

}
#endif
