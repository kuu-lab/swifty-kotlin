#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func externalMemberExtensionPropertyReferencesRunWithRepositoryStdlib() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.KProperty
            import kotlin.reflect.KProperty2
            import kotlin.jvm.internal.PropertyReference2
            import kotlin.jvm.internal.PropertyReference2Impl
            import kotlin.jvm.internal.Reflection

            class Wrapper {
                val String.suffix: String by Delegate()
                fun read(value: String) = value.suffix
            }

            class Delegate {
                operator fun getValue(receiver: String, property: KProperty<*>): String =
                    receiver + ":" + property.name
            }

            fun main() {
                val wrapper = Wrapper()
                println(wrapper.read("receiver"))
                val reference: KProperty2<Any?, Any?, Any?> = Reflection.property2(
                    PropertyReference2Impl(Wrapper::class.java, "suffix", "getSuffix(Ljava/lang/String;)Ljava/lang/String;", 0)
                )
                println(reference.get(wrapper, "get"))
                println(reference.getter(wrapper, "getter"))
                println(reference(wrapper, "invoke"))
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.stdout == "receiver:suffix\nget:suffix\ngetter:suffix\ninvoke:suffix\n")
            #expect(result.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func propertyReferencesMatchStructuralFunctionArguments() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = "package fixture\nclass Slot(val isLive: Boolean)"
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Slot
            class Local(val isLive: Boolean)
            fun main() {
                println(listOf(Slot(false), Slot(true)).any(Slot::isLive))
                println(listOf(Local(false)).any(Local::isLive))
                val bound: () -> Boolean = Local(true)::isLive
                println(bound())
                val property: kotlin.reflect.KProperty1<Slot, Boolean> = Slot::isLive
                println(property.get(Slot(true)))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "true\nfalse\ntrue\ntrue\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func qualifiedJavaSAMConstructorUsesTheNestedInterface() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public final class Owner {
                public interface Listener { void accept(String value); }
                public static void fire(Listener listener) { listener.accept("nested"); }
            }
            """.write(to: root.appendingPathComponent("Owner.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies")
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes.path, "Owner.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let main = """
            import fixture.Owner
            fun main() {
                val listener = Owner.Listener { value -> println(value) }
                Owner.fire(listener)
            }
            """
            try assertJVMOutputInWorkspace(main, root: root, expected: "nested\n", moduleName: "M22", inputName: "Main.kt", classpath: [classes.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}
#endif
