#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedDelegatedPropertySubstitutesTransitiveGenericArguments() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            package api
            data class Envelope<T>(val content: T)
            fun label(envelope: Envelope<String>): String = envelope.content
            interface Key<T> {
                val id: Envelope<T>
            }
            interface NamedKey<T> : Key<T>
            class ConcreteKey : NamedKey<String> by object : NamedKey<String> {
                override val id: Envelope<String> = Envelope("session")
            }
            class ForwardingKey<T>(key: NamedKey<T>) : NamedKey<T> by key
            """
            try source.write(to: root.appendingPathComponent("Library.kt"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Library.kt", "-d", dependency.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = """
            import api.ConcreteKey
            import api.Key
            import api.label
            fun main() {
                val key = ConcreteKey()
                println(label(key.id).uppercase())
                val interfaceKey: Key<String> = key
                println(label(interfaceKey.id))
            }
            """
            let classpath = [dependency.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", consumer)], classpath: classpath, expected: "SESSION\nsession\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedClassImplementsKotlinInterfaceProperties() throws {
        try withWorkspace { root in
            let dependency = root.appendingPathComponent("provider.jar")
            let source = """
            package fixture
            interface Properties { val text: String }
            class Implementation : Properties { override val text = "implementation" }
            """
            try source.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let built = try jvmTool("kotlinc", ["Provider.kt", "-d", dependency.path], root: root)
            try #require(built.exitCode == 0, "\(built.stderr)")
            let consumer = """
            import fixture.Implementation
            import fixture.Properties
            fun main() {
                val concrete = Implementation()
                val abstract: Properties = concrete
                println(concrete.text)
                println(abstract.text)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", consumer)], classpath: [dependency.path], expected: "implementation\nimplementation\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func inheritedBeanSetterUsesThePublicOverrideOwner() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public class Base<T> {
                private T value;
                public T getValue() { return value; }
                protected void setValue(T next) { value = next; }
            }
            """.write(to: root.appendingPathComponent("Base.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public class Mutable<T> extends Base<T> {
                @Override public void setValue(T next) { super.setValue(next); }
            }
            """.write(to: root.appendingPathComponent("Mutable.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Base.java", "Mutable.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Mutable
            fun main() {
                val mutable = Mutable<String>()
                mutable.value = "outside"
                println(mutable.value)
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "outside\n", moduleName: "M22", inputName: "Main.kt", classpath: [classes], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}
#endif
