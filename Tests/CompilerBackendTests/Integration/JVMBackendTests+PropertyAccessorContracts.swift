#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func inlineJvmPropertyAccessorsMatchKotlincAndConsumers() throws {
        try withWorkspace { root in
            let source = """
            inline val String.doubledLength: Int get() = length * 2

            class Box {
                var raw = 0
                inline var value: Int
                    get() = raw
                    set(v) { raw = v }
            }

            class OrdinaryBox {
                var value: Int = 1
            }

            fun main() {
                println("abc".doubledLength)
                val box = Box()
                box.value = 7
                println(box.value)
                val ordinary = OrdinaryBox()
                ordinary.value = 9
                println(ordinary.value)
            }
            """
            let compilation = try compile(source, root: root, mode: .jvmJar)
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")

            let runtime = try m11Runtime()
            let artifact = root.appendingPathComponent("hello.jar").path
            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            let reference = root.appendingPathComponent("reference.jar").path
            let generatedRun = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            let referenceRun = try java(["-cp", reference + ":" + runtime, "HelloKt"])
            #expect(generatedRun.exitCode == 0)
            #expect(generatedRun.stderr.isEmpty)
            #expect(referenceRun.exitCode == 0)
            #expect(referenceRun.stderr.isEmpty)
            #expect(generatedRun.stdout == "6\n7\n9\n")
            #expect(generatedRun.stdout == referenceRun.stdout)

            try """
            public class JavaInlinePropertyConsumer {
                public static void main(String[] args) {
                    System.out.println(HelloKt.getDoubledLength("abcd"));
                    Box box = new Box();
                    box.setValue(11);
                    System.out.println(box.getValue());
                    OrdinaryBox ordinary = new OrdinaryBox();
                    ordinary.setValue(13);
                    System.out.println(ordinary.getValue());
                }
            }
            """.write(to: root.appendingPathComponent("JavaInlinePropertyConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", artifact + ":" + runtime, "JavaInlinePropertyConsumer.java"], root: root)
            let javaRun = try java(["-cp", root.path + ":" + artifact + ":" + runtime, "JavaInlinePropertyConsumer"])
            #expect(javaRun.exitCode == 0)
            #expect(javaRun.stderr.isEmpty)
            #expect(javaRun.stdout == "8\n11\n13\n")

            try """
            import kotlin.reflect.KMutableProperty1
            import kotlin.reflect.full.memberProperties

            fun main() {
                println("abcd".doubledLength)
                val box = Box()
                box.value = 17
                println(box.value)
                println(String::doubledLength.getter.isInline)
                val inlineValue = Box::class.memberProperties.single { it.name == "value" } as KMutableProperty1<Box, Int>
                println(inlineValue.getter.isInline)
                println(inlineValue.setter.isInline)
                val ordinaryValue = OrdinaryBox::class.memberProperties.single { it.name == "value" } as KMutableProperty1<OrdinaryBox, Int>
                println(ordinaryValue.getter.isInline)
                println(ordinaryValue.setter.isInline)
            }
            """.write(to: root.appendingPathComponent("KotlinInlinePropertyConsumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["KotlinInlinePropertyConsumer.kt", "-cp", artifact + ":" + runtime, "-d", "kotlin-consumer.jar"], root: root)
            let kotlinRun = try java(["-cp", root.appendingPathComponent("kotlin-consumer.jar").path + ":" + artifact + ":" + runtime, "KotlinInlinePropertyConsumerKt"])
            #expect(kotlinRun.exitCode == 0)
            #expect(kotlinRun.stderr.isEmpty)
            #expect(kotlinRun.stdout == "8\n17\ntrue\ntrue\ntrue\nfalse\nfalse\n")
        }
    }

    @Test
    func inlineJvmPropertiesContinueRejectingBackingFields() throws {
        let invalidSources = [
            "inline val initialized: Int = 1\nfun main() { println(initialized) }",
            "inline val explicitField: Int get() = field\nfun main() { println(explicitField) }",
        ]
        for source in invalidSources {
            try withWorkspace { root in
                let compilation = try compile(source, root: root, mode: .jvmJar)
                #expect(compilation.0 != 0, "KSwiftK accepted an inline property with a backing field.")
                #expect(!compilation.1.map(\.message).joined(separator: "\n").contains("Unsupported JVM property declaration"))

                let runtime = try m11Runtime()
                try source.write(to: root.appendingPathComponent("invalid.kt"), atomically: true, encoding: .utf8)
                do {
                    _ = try jvmTool("kotlinc", ["invalid.kt", "-cp", runtime, "-d", "invalid.jar"], root: root)
                    Issue.record("kotlinc accepted an inline property with a backing field.")
                } catch CommandRunnerError.nonZeroExit(let error) {
                    #expect(error.stderr.localizedCaseInsensitiveContains("inline property cannot have a backing field"))
                }
            }
        }
    }
}

extension JVMBackendTests {

    @Test(.enabled(
        if: LeanSignatureClassRefsPlanner.classReferences(
            in: "<R:Ljava/lang/Object;>Ljava/lang/Object;Lkotlin/Function<TR;>;"
        ) != nil,
        "Requires signature scan capacity for the generated kotlin.Function class (KUU-5064)."
    ))
    func emittedPropertySignaturesReadBackInJavaAndKotlin() throws {
        try withWorkspace { root in
            let source = """
            @Target(AnnotationTarget.PROPERTY)
            annotation class Mark

            class IntDelegate(private var stored: Int) {
                operator fun getValue(owner: Any?, property: Any?): Int = stored
                operator fun setValue(owner: Any?, property: Any?, value: Int) { stored = value }
            }

            const val TOP: Int = 3

            class Holder {
                @Mark var delegated: Int by IntDelegate(5)
                var plain: Int = 6
                val computed: Int get() = 8
                companion object {
                    const val ANSWER: Int = 11
                }
            }

            interface Exposed {
                companion object {
                    @JvmField val moved: Int = 13
                }
            }
            """
            let compiled = try compile(source, root: root, mode: .jvmJar)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let artifact = root.appendingPathComponent("hello.jar").path
            let runtime = try m11Runtime()
            let metadataJar = try kotlinMetadataJar()
            let classpath = artifact + ":" + runtime

            try """
            import java.lang.reflect.Modifier;

            public class JavaConsumer {
                public static void main(String[] args) throws Exception {
                    if (HelloKt.TOP != 3 || Holder.ANSWER != 11 || Exposed.moved != 13)
                        throw new AssertionError("Incorrect static fields");
                    if (Holder.class.getDeclaredField("delegated$delegate").getType() != IntDelegate.class)
                        throw new AssertionError("Incorrect delegate storage");
                    if (Holder.class.getDeclaredMethod("getDelegated$annotations").getAnnotation(Mark.class) == null)
                        throw new AssertionError("Missing property annotation");
                    if (!Modifier.isStatic(Exposed.class.getDeclaredField("moved").getModifiers()))
                        throw new AssertionError("Incorrect relocated field owner");
                    for (var field : Exposed.Companion.class.getDeclaredFields())
                        if (field.getName().equals("moved")) throw new AssertionError("Duplicate relocated field");
                    Holder holder = new Holder();
                    holder.setDelegated(17);
                    if (holder.getDelegated() != 17) throw new AssertionError("Delegated accessors");
                    System.out.println("OK");
                }
            }
            """.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", classpath, "JavaConsumer.java"], root: root)
            let javaResult = try java(["-cp", root.path + ":" + classpath, "JavaConsumer"])
            #expect(javaResult.stdout == "OK\n")

            try #"""
            import kotlin.metadata.KmProperty
            import kotlin.metadata.jvm.*

            fun property(owner: Class<*>, name: String): KmProperty {
                val metadata = KotlinClassMetadata.readStrict(owner.getAnnotation(Metadata::class.java))
                val properties = when (metadata) {
                    is KotlinClassMetadata.FileFacade -> metadata.kmPackage.properties
                    is KotlinClassMetadata.Class -> metadata.kmClass.properties
                    else -> error("Unexpected metadata on $owner")
                }
                return properties.single { it.name == name }
            }

            fun main() {
                val top = property(Class.forName("HelloKt"), "TOP")
                check(top.fieldSignature == JvmFieldSignature("TOP", "I"))
                check(top.getterSignature == null && top.setterSignature == null)

                val answer = property(Holder.Companion::class.java, "ANSWER")
                check(answer.fieldSignature == JvmFieldSignature("ANSWER", "I"))
                check(answer.getterSignature == null && !answer.isMovedFromInterfaceCompanion)

                val delegated = property(Holder::class.java, "delegated")
                check(delegated.fieldSignature == JvmFieldSignature("delegated\$delegate", "LIntDelegate;"))
                check(delegated.getterSignature == JvmMethodSignature("getDelegated", "()I"))
                check(delegated.setterSignature == JvmMethodSignature("setDelegated", "(I)V"))
                check(delegated.syntheticMethodForAnnotations == JvmMethodSignature("getDelegated\$annotations", "()V"))

                val plain = property(Holder::class.java, "plain")
                check(plain.fieldSignature == JvmFieldSignature("plain", "I"))
                check(plain.syntheticMethodForAnnotations == null)

                val computed = property(Holder::class.java, "computed")
                check(computed.fieldSignature == null && computed.setterSignature == null)
                check(computed.getterSignature == JvmMethodSignature("getComputed", "()I"))

                val moved = property(Exposed.Companion::class.java, "moved")
                check(moved.fieldSignature == JvmFieldSignature("moved", "I"))
                check(moved.isMovedFromInterfaceCompanion)
                check(moved.getterSignature == null && moved.setterSignature == null)

                val holder = Holder()
                check(holder.delegated == 5)
                holder.delegated = 19
                check(holder.delegated == 19 && holder.plain == 6 && holder.computed == 8)
                check(TOP == 3 && Holder.ANSWER == 11)
                val field = Exposed::class.java.getDeclaredField(requireNotNull(moved.fieldSignature).name)
                check(field.getInt(null) == 13)
                println("OK")
            }
            """#.write(to: root.appendingPathComponent("KotlinConsumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["KotlinConsumer.kt", "-cp", classpath + ":" + metadataJar, "-d", "consumer.jar"], root: root)
            let kotlinResult = try java([
                "-cp", root.appendingPathComponent("consumer.jar").path + ":" + classpath + ":" + metadataJar,
                "KotlinConsumerKt",
            ])
            #expect(kotlinResult.stdout == "OK\n")
        }
    }
}
#endif
