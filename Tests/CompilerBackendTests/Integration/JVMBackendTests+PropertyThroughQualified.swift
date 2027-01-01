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

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func zeroReceiverSetterInheritsItsPhysicalFunctionType(mode: EmitMode) throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let consumer = """
                package setterprobe
                import kotlin.reflect.KMutableProperty0
                fun direct(property: KMutableProperty0<Int>, value: Int) { property.setter.invoke(value) }
                fun setter(property: KMutableProperty0<Int>): KMutableProperty0.Setter<Int> = property.setter
                fun throughSetter(setter: KMutableProperty0.Setter<Int>, value: Int) { setter(value) }
                fun asFunction(property: KMutableProperty0<Int>): (Int) -> Unit = property.setter
                fun nullable(property: KMutableProperty0<String?>): (String?) -> Unit = property.setter
                fun ordinary(property: KMutableProperty0<Int>, value: Int) { property.set(value) }
                fun read(property: KMutableProperty0<Int>): Int = property.get()
                class Setter { fun invoke(value: Int): Int = value + 1 }
                fun namesake(setter: Setter): Int = setter.invoke(76)
                """
            let driver = """
                import setterprobe.*
                var number = 7
                var text: String? = "value"
                fun main() {
                    direct(::number, 11)
                    println(number)
                    throughSetter(setter(::number), 17)
                    println(number)
                    asFunction(::number)(31)
                    println(number)
                    nullable(::text)(null)
                    println(text)
                    ordinary(::number, 41)
                    println(read(::number))
                    println(namesake(Setter()))
                }
                """
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try driver.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let oracle = root.appendingPathComponent("oracle.jar")
            let oracleBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", oracle.path], root: root)
            try #require(oracleBuild.exitCode == 0, "\(oracleBuild.stderr)")
            let referenceCP = ([reference.path, oracle.path] + runtime).joined(separator: ":")
            let referenceRun = try java(["-Xverify:all", "-cp", referenceCP, "OracleKt"])
            try #require(referenceRun.exitCode == 0, "\(referenceRun.stderr)")
            #expect(referenceRun.stdout == "11\n17\n31\nnull\n41\n77\n")
            let (app, exit, diagnostics) = try m22Build(root: root,
                sources: [("Consumer.kt", consumer)], name: mode == .jvmJar ? "setter.jar" : "setter-classes",
                mode: mode, classpath: runtime)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let appCP = ([app.path, oracle.path] + runtime).joined(separator: ":")
            let run = try java(["-Xverify:all", "-cp", appCP, "OracleKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == referenceRun.stdout)
            #expect(run.stderr.isEmpty)
            let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", appCP, "setterprobe.ConsumerKt"], root: root)
            try #require(listing.exitCode == 0, "\(listing.stderr)")
            #expect(listing.stdout.contains("InterfaceMethod kotlin/reflect/KMutableProperty0.getSetter:()Lkotlin/reflect/KMutableProperty0$Setter;"))
            #expect(listing.stdout.contains("InterfaceMethod kotlin/reflect/KMutableProperty0.set:(Ljava/lang/Object;)V"))
            for method in ["direct", "throughSetter"] {
                let body = try #require(listing.stdout.components(separatedBy: " " + method + "(").dropFirst().first?
                    .components(separatedBy: "  public static ").first)
                #expect(body.contains("invoke:(Ljava/lang/Object;)Ljava/lang/Object;"))
            }
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func twoReceiverReflectionUsesDeclaredClassfileContract(mode: EmitMode) throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let consumer = """
                package propertyprobe
                import kotlin.reflect.KProperty2
                fun read(value: KProperty2<Any?, Any?, Any?>, first: Any?, second: Any?): Any? = value.get(first, second)
                fun delegate(value: KProperty2<Any?, Any?, Any?>, first: Any?, second: Any?): Any? = value.getDelegate(first, second)
                fun invoke(value: KProperty2<Any?, Any?, Any?>, first: Any?, second: Any?): Any? = value(first, second)
                fun getter(value: KProperty2<Any?, Any?, Any?>): KProperty2.Getter<Any?, Any?, Any?> = value.getter
                fun invokeGetter(value: KProperty2.Getter<Any?, Any?, Any?>, first: Any?, second: Any?): Any? = value(first, second)
                fun asFunction(value: KProperty2<Any?, Any?, Any?>): (Any?, Any?) -> Any? = value
                """
            let driver = """
                import propertyprobe.*
                import kotlin.reflect.KProperty2
                import kotlin.reflect.full.memberExtensionProperties
                class Host(val suffix: String) {
                    val String.text: String get() = this + suffix
                    val String.nullable: String? get() = null
                }
                @Suppress("UNCHECKED_CAST")
                fun main() {
                    val host = Host(":ok")
                    val p = Host::class.memberExtensionProperties.single { it.name == "text" } as KProperty2<Any?, Any?, Any?>
                    val n = Host::class.memberExtensionProperties.single { it.name == "nullable" } as KProperty2<Any?, Any?, Any?>
                    println(read(p, host, "get"))
                    println(invoke(p, host, "invoke"))
                    println(invokeGetter(getter(p), host, "getter"))
                    println(asFunction(p)(host, "function"))
                    println(delegate(p, host, "delegate"))
                    println(read(n, host, "null"))
                    println(invokeGetter(getter(n), host, "nullGetter"))
                }
                """
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try driver.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let oracle = root.appendingPathComponent("oracle.jar")
            let oracleBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", oracle.path], root: root)
            try #require(oracleBuild.exitCode == 0, "\(oracleBuild.stderr)")
            let referenceCP = ([reference.path, oracle.path] + runtime).joined(separator: ":")
            let referenceRun = try java(["-cp", referenceCP, "OracleKt"])
            try #require(referenceRun.exitCode == 0, "\(referenceRun.stderr)")
            #expect(referenceRun.stdout == "get:ok\ninvoke:ok\ngetter:ok\nfunction:ok\nnull\nnull\nnull\n")
            let (app, exit, diagnostics) = try m22Build(root: root,
                sources: [("Consumer.kt", consumer)], name: mode == .jvmJar ? "property.jar" : "property-classes",
                mode: mode, classpath: runtime)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let appCP = ([app.path, oracle.path] + runtime).joined(separator: ":")
            let run = try java(["-cp", appCP, "OracleKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == referenceRun.stdout)
            #expect(run.stderr.isEmpty)
            let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", appCP, "propertyprobe.ConsumerKt"], root: root)
            try #require(listing.exitCode == 0, "\(listing.stderr)")
            #expect(listing.stdout.contains("InterfaceMethod kotlin/reflect/KProperty2.get:(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;"))
            #expect(listing.stdout.contains("InterfaceMethod kotlin/reflect/KProperty2.getDelegate:(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;"))
            #expect(listing.stdout.contains("InterfaceMethod kotlin/reflect/KProperty2.getGetter:()Lkotlin/reflect/KProperty2$Getter;"))
            for method in ["invoke", "invokeGetter"] {
                let body = try #require(listing.stdout.components(separatedBy: " " + method + "(").dropFirst().first?
                    .components(separatedBy: "  public static ").first)
                #expect(body.contains("invoke:(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;"))
            }
        }
    }
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func zeroReceiverGetterInheritsItsPhysicalFunctionType(mode: EmitMode) throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let consumer = """
                package getterprobe
                import kotlin.reflect.KProperty0
                fun direct(property: KProperty0<Int>): Int = property.getter.invoke()
                fun getter(property: KProperty0<Int>): KProperty0.Getter<Int> = property.getter
                fun throughGetter(getter: KProperty0.Getter<Int>): Int = getter()
                fun asFunction(property: KProperty0<Int>): () -> Int = property.getter
                fun nullable(property: KProperty0<String?>): () -> String? = property.getter
                fun ordinary(property: KProperty0<Int>): Int = property.get()
                fun outerInvoke(property: KProperty0<Int>): Int = property()
                class Getter { fun invoke(): Int = 77 }
                fun namesake(getter: Getter): Int = getter.invoke()
                """
            let driver = """
                import getterprobe.*
                var number = 7
                val missing: String? = null
                fun main() {
                    println(direct(::number))
                    println(throughGetter(getter(::number)))
                    println(asFunction(::number)())
                    println(nullable(::missing)())
                    number = 11
                    println(ordinary(::number))
                    println(outerInvoke(::number))
                    println(namesake(Getter()))
                }
                """
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try driver.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let oracle = root.appendingPathComponent("oracle.jar")
            let oracleBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", oracle.path], root: root)
            try #require(oracleBuild.exitCode == 0, "\(oracleBuild.stderr)")
            let referenceCP = ([reference.path, oracle.path] + runtime).joined(separator: ":")
            let referenceRun = try java(["-Xverify:all", "-cp", referenceCP, "OracleKt"])
            try #require(referenceRun.exitCode == 0, "\(referenceRun.stderr)")
            #expect(referenceRun.stdout == "7\n7\n7\nnull\n11\n11\n77\n")
            let (app, exit, diagnostics) = try m22Build(root: root,
                sources: [("Consumer.kt", consumer)], name: mode == .jvmJar ? "getter.jar" : "getter-classes",
                mode: mode, classpath: runtime)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let appCP = ([app.path, oracle.path] + runtime).joined(separator: ":")
            let run = try java(["-Xverify:all", "-cp", appCP, "OracleKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == referenceRun.stdout)
            #expect(run.stderr.isEmpty)
            let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", appCP, "getterprobe.ConsumerKt"], root: root)
            try #require(listing.exitCode == 0, "\(listing.stderr)")
            #expect(listing.stdout.contains("InterfaceMethod kotlin/reflect/KProperty0.getGetter:()Lkotlin/reflect/KProperty0$Getter;"))
            #expect(listing.stdout.contains("InterfaceMethod kotlin/reflect/KProperty0.get:()Ljava/lang/Object;"))
            for method in ["direct", "throughGetter", "outerInvoke"] {
                let body = try #require(listing.stdout.components(separatedBy: " " + method + "(").dropFirst().first?
                    .components(separatedBy: "  public static ").first)
                #expect(body.contains("invoke:()Ljava/lang/Object;"))
            }
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func zeroReceiverPropertyInheritsItsPhysicalInvocation(mode: EmitMode) throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let consumer = """
                package propertyouter
                import kotlin.reflect.KProperty0
                fun direct(property: KProperty0<Int>): Int = property()
                fun explicit(property: KProperty0<Int>): Int = property.invoke()
                fun converted(property: KProperty0<Int>): () -> Int = property
                fun widened(property: KProperty0<Int>): () -> Number = property
                fun nullable(property: KProperty0<Int>?): (() -> Int)? = property
                fun ordinary(property: KProperty0<Int>): Int = property.get()
                fun getter(property: KProperty0<Int>): Int = property.getter.invoke()
                fun delegate(property: KProperty0<Int>): Any? = property.getDelegate()
                """
            let oracle = """
                import propertyouter.*
                val sample = 23
                fun main() {
                    val p = ::sample
                    println(direct(p))
                    println(explicit(p))
                    println(converted(p) === p)
                    println(widened(p) === p)
                    println(nullable(p) === p)
                    println(nullable(null) == null)
                    println(converted(p)())
                    println(widened(p)())
                    println(ordinary(p))
                    println(getter(p))
                    println(delegate(p) == null)
                }
                """
            let wrong = """
                import kotlin.reflect.KProperty0
                fun wrong(property: KProperty0<Int>): () -> String = property
                """
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try oracle.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            try wrong.write(to: root.appendingPathComponent("Wrong.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let caller = root.appendingPathComponent("oracle.jar")
            let callerBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", caller.path], root: root)
            try #require(callerBuild.exitCode == 0, "\(callerBuild.stderr)")
            let referenceRun = try java(["-cp", ([reference.path, caller.path] + runtime).joined(separator: ":"), "OracleKt"])
            #expect(referenceRun.stdout == "23\n23\ntrue\ntrue\ntrue\ntrue\n23\n23\n23\n23\ntrue\n")
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Consumer.kt", consumer)],
                name: mode == .jvmJar ? "property.jar" : "property-classes", mode: mode, classpath: runtime)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let appCP = ([app.path, caller.path] + runtime).joined(separator: ":")
            let run = try java(["-cp", appCP, "OracleKt"])
            #expect(run.stdout == referenceRun.stdout)
            #expect(run.stderr.isEmpty)
            let listing = try javap(["-p", "-c", "-s", "-classpath", appCP, "propertyouter.ConsumerKt"])
            try #require(listing.exitCode == 0, "\(listing.stderr)")
            for method in ["direct", "explicit", "getter"] {
                let body = try #require(listing.stdout.components(separatedBy: " " + method + "(").dropFirst().first?
                    .components(separatedBy: "  public static ").first)
                #expect(body.contains("kotlin/jvm/functions/Function0.invoke:()Ljava/lang/Object;"))
            }
            for method in ["converted", "widened", "nullable"] {
                let body = try #require(listing.stdout.components(separatedBy: " " + method + "(").dropFirst().first?
                    .components(separatedBy: "  public static ").first)
                #expect(body.contains("descriptor: (Lkotlin/reflect/KProperty0;)Lkotlin/jvm/functions/Function0;"))
            }
            for descriptor in ["KProperty0.get:()Ljava/lang/Object;", "KProperty0.getDelegate:()Ljava/lang/Object;",
                               "KProperty0.getGetter:()Lkotlin/reflect/KProperty0$Getter;"] {
                #expect(listing.stdout.contains("kotlin/reflect/" + descriptor))
            }
            let officialNegative: CommandResult
            do {
                officialNegative = try jvmTool("kotlinc", ["Wrong.kt", "-d", "wrong-reference.jar"], root: root)
            } catch let CommandRunnerError.nonZeroExit(result) {
                officialNegative = result
            }
            try #require(officialNegative.exitCode != 0)
            #expect(officialNegative.stderr.contains("return type mismatch"), "\(officialNegative.stderr)")
            let (_, negativeExit, negativeDiagnostics) = try m22Build(root: root,
                sources: [("Wrong.kt", wrong)], name: mode == .jvmJar ? "wrong.jar" : "wrong-classes",
                mode: mode, classpath: runtime)
            #expect(negativeExit != 0)
            #expect(negativeDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" })
        }
    }

}
#endif
