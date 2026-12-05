#if canImport(Testing)
@testable import CompilerCore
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
#endif
