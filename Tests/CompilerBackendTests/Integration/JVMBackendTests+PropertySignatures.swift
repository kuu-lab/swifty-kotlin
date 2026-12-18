#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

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
