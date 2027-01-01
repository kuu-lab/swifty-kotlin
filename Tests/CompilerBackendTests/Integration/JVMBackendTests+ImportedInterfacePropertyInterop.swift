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

extension JVMBackendTests {
    @Test
    func importedGenericExtensionPropertiesPreserveReceiverBounds() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture
            class Wrapper<T>(private val value: T) {
                infix fun same(other: T): Boolean = value == other
            }
            val <T> T.wrapped: Wrapper<T> get() = Wrapper(this)
            val <T : CharSequence> T.copy: T get() = this
            """.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let provider = try jvmTool("kotlinc", ["Provider.kt", "-d", "provider.jar"], root: root)
            try #require(provider.exitCode == 0, "\(provider.stderr)")
            let cp = [root.appendingPathComponent("provider.jar").path, stdlib.path]
            let (app, status, diagnostics) = try m22Build(
                root: root,
                sources: [("Main.kt", """
                import fixture.wrapped
                import fixture.copy
                fun main() {
                    val copy: String = "item".copy
                    println(copy.wrapped same "item")
                }
                """)],
                name: "app.jar", classpath: cp
            )
            try #require(status == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", ([app.path] + cp).joined(separator: ":"), "MainKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "true\n")
            let (_, invalid, _) = try m22Build(
                root: root,
                sources: [("Wrong.kt", "import fixture.copy\nfun main() { println(1.copy) }")],
                name: "wrong.jar", classpath: cp
            )
            #expect(invalid != 0)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: ["disable", "no-compatibility"], [EmitMode.jvmClass, .jvmJar])
    func importedDefaultBodyMetadataOnlyAppliesToInterfaceMethods(abi: String, mode: EmitMode) throws {
        try withWorkspace { root in
            let provider = """
                package dependency
                interface Options {
                    val label: String get() = "option"
                    fun describe(value: String): String = label + " " + value
                    fun required(): String
                }
                interface Detailed : Options
                class Concrete { fun plain(): String = "class" }
                class Provided : Detailed { override fun required(): String = "required" }
                """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let built = try jvmTool("kotlinc", ["-jvm-default=" + abi, "Provider.kt", "-d", library.path], root: root)
            try #require(built.exitCode == 0, "\(built.stderr)")
            let runtime = try m11Runtime()
            let classpath = [library.path] + runtime.components(separatedBy: ":")
            let source = """
                import dependency.Options
                import dependency.Provided
                import dependency.Concrete
                fun main() {
                    val inherited: Options = Provided()
                    println(inherited.label)
                    println(inherited.describe("value"))
                    println(inherited.required())
                    println(Concrete().plain())
                }
                """
            let compiled = try compile(source, root: root, mode: mode, classpath: classpath)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let run = try java(["-Xverify:all", "-cp", ([output.path] + classpath).joined(separator: ":"), "HelloKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "option\noption value\nrequired\nclass\n")
        }
    }

    @Test(arguments: ["disable", "no-compatibility", "enable"])
    func implementsImportedKotlinInterfaceDefaults(abi: String) throws {
        try withWorkspace { root in
            try """
            package dependency

            interface Options {
                val label: String get() = "option"
                fun describe(value: String): String = label + " " + value
            }

            interface Detailed : Options
            """.write(to: root.appendingPathComponent("Defaults.kt"), atomically: true, encoding: .utf8)
            let built = try jvmTool("kotlinc", ["-jvm-default=" + abi, "Defaults.kt", "-d", "defaults.jar"], root: root)
            try #require(built.exitCode == 0, "\(built.stderr)")
            let dependency = root.appendingPathComponent("defaults.jar").path
            let consumer = """
            import dependency.Detailed
            import dependency.Options

            interface Local : Detailed
            class Inherited : Local
            class Customized : Local {
                override val label = "custom"
                override fun describe(value: String): String = label + "=" + value
            }

            fun main() {
                val inherited: Options = Inherited()
                println(inherited.label)
                println(inherited.describe("value"))
                val customized: Options = Customized()
                println(customized.describe("value"))
            }
            """
            for mode: EmitMode in [.jvmClass, .jvmJar] {
                try assertJVMOutputInWorkspace(
                    consumer,
                    root: root,
                    expected: "option\noption value\ncustom=value\n",
                    mode: mode,
                    classpath: [dependency],
                    runtimeClasspath: m11Runtime().components(separatedBy: ":"),
                    useJarLauncher: false
                )
                let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
                let bytecode = try javap(["-cp", output.path, "-p", "-c", "Inherited"])
                try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
                if abi == "disable" {
                    #expect(bytecode.stdout.contains("dependency/Options$DefaultImpls.getLabel:(Ldependency/Options;)Ljava/lang/String;"))
                } else if abi == "no-compatibility" {
                    #expect(!bytecode.stdout.contains("$DefaultImpls"))
                }
            }
        }
    }

    @Test
    func legacyDefaultGettersRequireConcretePropertiesAndOwnedHelpers() throws {
        try withWorkspace { root in
            let library = root.appendingPathComponent("library")
            try """
                package dependency
                interface Missing { val text: String get() = "missing" }
                interface Namesake { val text: String get() = "namesake" }
                interface Mismatch { val text: String get() = "mismatch" }
                interface Required { val text: String; fun present(): Boolean = true }
                interface Writable { var text: String }
                """.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let built = try jvmTool("kotlinc", ["-jvm-default=disable", "Provider.kt", "-d", library.path], root: root)
            try #require(built.exitCode == 0, "\(built.stderr)")
            for owner in ["Missing", "Namesake"] {
                try FileManager.default.removeItem(at: library.appendingPathComponent("dependency/\(owner)$DefaultImpls.class"))
            }
            let namesake = root.appendingPathComponent("Namesake$DefaultImpls.java")
            try """
                package dependency;
                public final class Namesake$DefaultImpls {
                    public static String getText(Namesake owner) { return "other"; }
                }
                """.write(to: namesake, atomically: true, encoding: .utf8)
            let fake = try javac(["-cp", library.path, "-d", library.path, namesake.path])
            try #require(fake.exitCode == 0, "\(fake.stderr)")
            try """
                package dependency
                interface Mismatch { val text: Int get() = 1 }
                interface Required { val text: String get() = "other" }
                """.write(to: root.appendingPathComponent("Other.kt"), atomically: true, encoding: .utf8)
            let other = try jvmTool("kotlinc", ["-jvm-default=disable", "Other.kt", "-d", "other.jar"], root: root)
            try #require(other.exitCode == 0, "\(other.stderr)")
            let swapped = try jvmTool("jar", ["xf", root.appendingPathComponent("other.jar").path,
                "dependency/Mismatch$DefaultImpls.class", "dependency/Required$DefaultImpls.class"], root: library)
            try #require(swapped.exitCode == 0, "\(swapped.stderr)")

            let owners = ["Missing", "Namesake", "Mismatch", "Required", "Writable"]
            let source = owners.map { "class Inherit\($0) : dependency.\($0)" }.joined(separator: "\n")
            let (exit, diagnostics) = try compile(source, root: root, classpath: [library.path])
            #expect(exit != 0)
            for owner in owners {
                #expect(diagnostics.contains {
                    $0.code == "KSWIFTK-SEMA-ABSTRACT"
                        && $0.message.contains("Class 'Inherit\(owner)' must override abstract member 'text'")
                }, "\(diagnostics.map(\.message))")
            }
        }
    }
}
#endif
