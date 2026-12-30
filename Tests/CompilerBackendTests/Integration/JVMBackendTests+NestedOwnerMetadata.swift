#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func classEmissionKeepsAnonymousPlansEligibleAfterEnclosingBodies() throws {
        try withWorkspace { root in
            let first = """
            package fixture
            interface Value { fun value(): Int = 7 }
            class Outer { class Nested : Value }
            fun make(): Value = object : Value { override fun value(): Int = 9 }
            interface Factory { fun create(): Value }
            fun factory(seed: Int): Factory = object : Factory {
                override fun create(): Value = object : Value {
                    override fun value(): Int = seed + 10
                }
            }
            class Creator {
                fun create(seed: Int): Value = object : Value {
                    override fun value(): Int = seed + 20
                }
            }
            """
            let source = """
            package fixture
            fun main() {
                println(Outer.Nested().value())
                println(make().value())
                println(factory(5).create().value())
                println(Creator().create(6).value())
            }
            """
            let runtime = try m11Runtime()
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let compiled = try compile(
                    source, root: root, mode: mode, inputName: "Hello.kt",
                    additionalSources: [("First.kt", first)]
                )
                try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
                let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
                let execution = try java(["-cp", artifact + ":" + runtime, "fixture.HelloKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == "7\n9\n15\n26\n")
                for name in ["Outer$Nested", "Value$DefaultImpls", "Creator$create$1",
                             "FirstKt$factory$1", "FirstKt$factory$1$create$1", "FirstKt$make$1"] {
                    let info = try jvmTool("javap", ["-p", "-classpath", artifact, "fixture." + name], root: root)
                    #expect(info.exitCode == 0, "\(info.stderr)")
                }
            }
        }
    }

    @Test
    func genericInnerSignaturePreservesOwnerArguments() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            let source = """
            class GenericOuter<T>(val value: T) {
                inner class Inner<U>(val other: U) {
                    inner class Deep<V>(val third: V)
                }
                class Static<W>(val value: W) {
                    inner class NestedInner<X>(val inner: X)
                }
            }
            class NonGenericOuter {
                inner class Inner<T>(val other: T)
            }
            interface OwnerSignatures {
                fun inner(): GenericOuter<String>.Inner<Int>
                fun nested(): GenericOuter.Static<String>
                fun deep(): GenericOuter<String>.Inner<Int>.Deep<Long>
                fun plain(): NonGenericOuter.Inner<String>
                fun boundary(): GenericOuter.Static<String>.NestedInner<Int>
                fun starred(): GenericOuter<*>.Inner<*>
            }
            """
            let result = try compile(source, root: root, mode: .jvmClass)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            try """
            public class GenericOwnerConsumer {
                static GenericOuter<String>.Inner<Integer> inner(OwnerSignatures value) { return value.inner(); }
                static GenericOuter.Static<String> nested(OwnerSignatures value) { return value.nested(); }
                static GenericOuter<String>.Inner<Integer>.Deep<Long> deep(OwnerSignatures value) { return value.deep(); }
                static NonGenericOuter.Inner<String> plain(OwnerSignatures value) { return value.plain(); }
                static GenericOuter.Static<String>.NestedInner<Integer> boundary(OwnerSignatures value) { return value.boundary(); }
                static GenericOuter<?>.Inner<?> starred(OwnerSignatures value) { return value.starred(); }
                public static void main(String[] args) throws Exception {
                    for (String name : new String[] {"inner", "nested", "deep", "plain", "boundary", "starred"})
                        System.out.println(name + "=" + OwnerSignatures.class.getMethod(name).getGenericReturnType().getTypeName());
                }
            }
            """.write(to: root.appendingPathComponent("GenericOwnerConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
            let reference = root.appendingPathComponent("reference.jar").path
            var outputs: [String] = []
            for classpath in [reference, artifact] {
                _ = try jvmTool("javac", ["-cp", classpath, "GenericOwnerConsumer.java"], root: root)
                let execution = try java(["-cp", root.path + ":" + classpath, "GenericOwnerConsumer"])
                #expect(execution.exitCode == 0)
                #expect(execution.stderr.isEmpty)
                outputs.append(execution.stdout)
            }
            #expect(outputs[0] == outputs[1])
            #expect(outputs[0].contains("GenericOuter<java.lang.String>$Inner<java.lang.Integer>"))
        }
    }
}

extension JVMBackendTests {
    @Test
    func kuu3654AnonymousAndLocalClassEnclosingMetadataMatchesReflection() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            let source = """
            interface Action { fun run() }
            val topLevel: Action = object : Action { override fun run() {} }

            class Container {
                class Nested
                inner class Inner

                fun create(): Action = object : Action { override fun run() {} }

                fun createFromLocalFunction(): Action {
                    fun build(): Action = object : Action { override fun run() {} }
                    return build()
                }

                fun createLocalClass(): Any {
                    class Local
                    return Local()
                }
            }

            class ConstructorContainer {
                var created: Action? = null

                constructor(marker: Int) {
                    created = object : Action { override fun run() {} }
                }
            }
            """
            let result = try compile(source, root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }

            let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let consumer = """
            import java.util.Arrays;

            public class InspectEnclosingMetadata {
                public static void main(String[] args) {
                    System.out.println(Arrays.toString(Arrays.stream(Container.class.getDeclaredClasses())
                        .map(Class::getSimpleName).sorted().toArray()));
                    System.out.println(Container.Nested.class.getDeclaringClass() == Container.class);
                    System.out.println(Container.Inner.class.getDeclaringClass() == Container.class);

                    Class<?> anonymous = new Container().create().getClass();
                    System.out.println(anonymous.isAnonymousClass());
                    System.out.println(anonymous.getEnclosingClass() == Container.class);
                    System.out.println(anonymous.getDeclaringClass() == null);
                    System.out.println("create".equals(anonymous.getEnclosingMethod().getName()));

                    Class<?> topLevelAnonymous = HelloKt.getTopLevel().getClass();
                    System.out.println(topLevelAnonymous.isAnonymousClass());
                    System.out.println(topLevelAnonymous.getEnclosingClass() == HelloKt.class);
                    System.out.println(topLevelAnonymous.getEnclosingMethod() == null);
                    System.out.println(topLevelAnonymous.getEnclosingConstructor() == null);

                    Class<?> localFunctionAnonymous = new Container().createFromLocalFunction().getClass();
                    System.out.println(localFunctionAnonymous.isAnonymousClass());
                    System.out.println(localFunctionAnonymous.getEnclosingMethod() != null
                        && localFunctionAnonymous.getEnclosingMethod().getDeclaringClass() == Container.class);

                    Class<?> local = new Container().createLocalClass().getClass();
                    System.out.println(local.isLocalClass());
                    System.out.println(local.getEnclosingClass() == Container.class);

                    Class<?> constructorAnonymous = new ConstructorContainer(1).getCreated().getClass();
                    System.out.println(constructorAnonymous.isAnonymousClass());
                    System.out.println(constructorAnonymous.getEnclosingConstructor() != null
                        && constructorAnonymous.getEnclosingConstructor().getDeclaringClass() == ConstructorContainer.class);
                    System.out.println(constructorAnonymous.getEnclosingMethod() == null);
                }
            }
            """
            try consumer.write(
                to: root.appendingPathComponent("InspectEnclosingMetadata.java"),
                atomically: true,
                encoding: .utf8
            )
            _ = try jvmTool(
                "javac",
                ["-cp", output, "-d", root.path, "InspectEnclosingMetadata.java"],
                root: root
            )
            let execution = try java(["-cp", root.path + ":" + output, "InspectEnclosingMetadata"])
            #expect(execution.stdout == """
            [Inner, Nested]
            true
            true
            true
            true
            true
            true
            true
            true
            true
            true
            true
            true
            true
            true
            true
            true
            true
            """ + "\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
