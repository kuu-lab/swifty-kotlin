#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func emittedMetadataContractsAreReadByKotlinc() throws {
        try withWorkspace { root in
            let library = """
            import kotlin.contracts.*

            fun verifyAndRun(
                unused: Int, condition: Boolean, once: () -> Unit, optional: () -> Unit,
                repeated: () -> Unit, ignored: () -> Unit
            ) {
                contract {
                    callsInPlace(repeated, InvocationKind.AT_LEAST_ONCE)
                    callsInPlace(ignored, InvocationKind.UNKNOWN)
                    returns() implies condition
                    callsInPlace(optional, InvocationKind.AT_MOST_ONCE)
                    callsInPlace(once, InvocationKind.EXACTLY_ONCE)
                }
                if (!condition) throw IllegalArgumentException()
                once()
                repeated()
            }

            fun unknownOnly(block: () -> Unit) {
                contract { callsInPlace(block, InvocationKind.UNKNOWN) }
                block()
            }

            fun plain() {}
            """
            let input = root.appendingPathComponent("hello.kt").path
            let artifact = root.appendingPathComponent("hello.jar").path
            let options = CompilerOptions(
                moduleName: "ContractLibrary", inputs: [input], outputPath: artifact,
                emit: .jvmJar, target: .hostDefault()
            )
            let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [input: Data(library.utf8)])
            try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics.map(\.message))")
            var program = try #require(frontend.context.jvmProgram)
            // Generic callback signatures can exhaust the unrelated class-reference scan's
            // output buffer. The consumer uses the official runtime and reads the Kotlin
            // metadata types directly.
            program.classes.removeAll(where: \.isRuntimeFallback)
            for index in program.functions.indices {
                program.functions[index].genericSignature = nil
            }
            frontend.context.jvmProgram = program
            try JVMCodegenPhase().run(frontend.context)
            let runtime = try m11Runtime()
            let metadataJar = try kotlinMetadataJar()
            let inspector = """
            @file:OptIn(kotlin.contracts.ExperimentalContracts::class)

            import kotlin.metadata.jvm.KotlinClassMetadata

            fun main() {
                val metadata = Class.forName("HelloKt").getAnnotation(Metadata::class.java)
                val facade = KotlinClassMetadata.readStrict(metadata) as KotlinClassMetadata.FileFacade
                val functions = facade.kmPackage.functions.associateBy { it.name }
                check(functions.getValue("plain").contract == null)
                check(functions.getValue("unknownOnly").contract == null)
                for (effect in functions.getValue("verifyAndRun").contract!!.effects) {
                    println(when (effect.type.name) {
                        "RETURNS_CONSTANT" -> {
                            check(effect.constructorArguments.isEmpty())
                            "return: ${effect.conclusion!!.parameterIndex}"
                        }
                        "CALLS" -> "${effect.invocationKind}: ${effect.constructorArguments.single().parameterIndex}"
                        else -> error("Unexpected effect: ${effect.type}")
                    })
                }
            }
            """
            try inspector.write(to: root.appendingPathComponent("InspectContracts.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["InspectContracts.kt", "-cp", metadataJar, "-d", "inspector.jar"], root: root)
            let inspectorJar = root.appendingPathComponent("inspector.jar").path
            let decoded = try java(["-cp", [inspectorJar, artifact, runtime, metadataJar].joined(separator: ":"), "InspectContractsKt"])
            #expect(decoded.stdout == """
            return: 2
            EXACTLY_ONCE: 3
            AT_MOST_ONCE: 4
            AT_LEAST_ONCE: 5

            """)

            let consumer = """
            fun consume(text: String?): Int {
                val length: Int
                var extra: Int
                verifyAndRun(0, text != null, { length = 40 }, {}, { extra = 2 }, {})
                return length + extra + text.length
            }

            fun main() { println(consume("ok")) }
            """
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Consumer.kt", "-cp", artifact, "-d", "consumer.jar"], root: root)
            let consumerJar = root.appendingPathComponent("consumer.jar").path
            let execution = try java(["-cp", [consumerJar, artifact, runtime].joined(separator: ":"), "ConsumerKt"])
            #expect(execution.stdout == "44\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func ownStdlibCheckAndErrorExportNormalReturnContractsToOfficialConsumers() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            fun checked(value: String?): Int { check(value != null); return value.length }
            fun typed(value: Any?): Int { check(value is String) { "type" }; return value.length }
            fun main() { println(checked("abc")); println(typed("text")) }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            let accepted = try jvmTool("kotlinc", ["consumer.kt", "-no-stdlib", "-no-reflect", "-classpath", library.path, "-d", "consumer.jar"], root: root)
            try #require(accepted.exitCode == 0, "\(accepted.stderr)")
            let execution = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.path, "ConsumerKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "3\n4\n")
            #expect(execution.stderr.isEmpty)
            try """
            fun unchecked(value: String?): Int { check(value == null); return value.length }
            """.write(to: root.appendingPathComponent("rejected.kt"), atomically: true, encoding: .utf8)
            do {
                _ = try jvmTool("kotlinc", ["rejected.kt", "-no-stdlib", "-no-reflect", "-classpath", library.path, "-d", "rejected.jar"], root: root)
                Issue.record("Kotlin consumer unexpectedly accepted the nullable receiver.")
            } catch let CommandRunnerError.nonZeroExit(rejected) {
                #expect(rejected.exitCode != 0)
                #expect(rejected.stderr.contains("nullable receiver"))
            }
        }
    }

    @Test
    func ownStdlibCheckAndErrorMetadataRecordsBooleanNormalReturnImplications() throws {
        let library = try ownStdlibLibrary()
        let runtime = try m11Runtime()
        let official = runtime.components(separatedBy: ":")
        let compiler = URL(fileURLWithPath: official[0]).deletingLastPathComponent().appendingPathComponent("kotlin-compiler.jar")
        try #require(FileManager.default.fileExists(atPath: compiler.path))
        try withWorkspace { root in
            try #"""
            import java.net.URL;
            import java.net.URLClassLoader;
            import java.lang.annotation.Annotation;
            import java.util.ArrayList;
            import java.util.Collections;
            import kotlin.Pair;
            import org.jetbrains.kotlin.metadata.ProtoBuf;
            import org.jetbrains.kotlin.metadata.jvm.deserialization.JvmNameResolver;
            import org.jetbrains.kotlin.metadata.jvm.deserialization.JvmProtoBufUtil;
            public class ContractConsumer {
                public static void main(String[] args) throws Exception {
                    URL[] paths = {new java.io.File(args[0]).toURI().toURL(), new java.io.File(args[1]).toURI().toURL()};
                    try (URLClassLoader loader = new URLClassLoader(paths, ClassLoader.getPlatformClassLoader())) {
                        Class<?> owner = loader.loadClass("kotlin.PreconditionsKt");
                        Annotation metadata = null;
                        for (Annotation value : owner.getDeclaredAnnotations()) {
                            if (value.annotationType().getName().equals("kotlin.Metadata")) metadata = value;
                        }
                        if (metadata == null) throw new AssertionError("Missing Kotlin metadata");
                        String[] d1 = (String[])metadata.annotationType().getMethod("d1").invoke(metadata);
                        String[] d2 = (String[])metadata.annotationType().getMethod("d2").invoke(metadata);
                        Pair<JvmNameResolver, ProtoBuf.Package> data = JvmProtoBufUtil.readPackageDataFrom(d1, d2);
                        ArrayList<String> rows = new ArrayList<>();
                        for (ProtoBuf.Function function : data.getSecond().getFunctionList()) {
                            if (!data.getFirst().getString(function.getName()).equals("check")) continue;
                            if (!function.hasContract() || function.getContract().getEffectCount() != 1) throw new AssertionError("Missing single contract");
                            ProtoBuf.Effect effect = function.getContract().getEffect(0);
                            if (!effect.hasConclusionOfConditionalEffect()) throw new AssertionError("Missing implication");
                            ProtoBuf.Expression condition = effect.getConclusionOfConditionalEffect();
                            rows.add(function.getValueParameterCount() + ":" + effect.getEffectType() + ":" + effect.getEffectConstructorArgumentCount() + ":" + condition.getValueParameterReference() + ":" + condition.getFlags() + ":" + condition.hasConstantValue());
                        }
                        Collections.sort(rows);
                        for (String row : rows) System.out.println(row);
                    }
                }
            }
            """#.write(to: root.appendingPathComponent("ContractConsumer.java"), atomically: true, encoding: .utf8)
            let classpath = compiler.path + ":" + runtime
            let compiled = try jvmTool("javac", ["-classpath", classpath, "ContractConsumer.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + classpath, "ContractConsumer", library.path, official[0]])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "1:RETURNS_CONSTANT:0:1:0:false\n2:RETURNS_CONSTANT:0:1:0:false\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
