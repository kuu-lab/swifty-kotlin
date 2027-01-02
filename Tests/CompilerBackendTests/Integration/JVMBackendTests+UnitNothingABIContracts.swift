#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func ownStdlibNothingReturnsKeepControlFlowAndNullableObjectBoundary() throws {
        let mode: EmitMode = .jvmClass
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let result = try compile("""
            fun <T> identity(value: T): T = value
            fun <T : Any> nullableBound(value: T?): T? = value
            fun recovered(value: String?): String = value ?: error("elvis")
            fun branch(value: Boolean): Int = if (value) 7 else error("branch")
            fun returned(): Int { return error("return") }
            fun never(value: Boolean): Nothing {
                if (value) throw IllegalStateException("throw")
                else error("tail")
            }
            fun <T : Nothing> upperFailure(): T = error("upper")
            fun <T> invokeFactory(block: () -> T): T = block()
            fun unitBlock() { println("unit") }
            fun main() {
                println(recovered("ok"))
                println(branch(true))
                val empty: Nothing? = null
                val erased: Any? = empty
                println(erased == null)
                println(identity<Nothing?>(null) == null)
                println(nullableBound<Nothing>(null) == null)
                unitBlock()
                try { recovered(null) }
                catch (failure: IllegalStateException) { println(failure.message) }
                try { branch(false) }
                catch (failure: IllegalStateException) { println(failure.message) }
                try { returned() }
                catch (failure: IllegalStateException) { println(failure.message) }
                try { never(true) }
                catch (failure: IllegalStateException) { println(failure.message) }
                try { never(false) }
                catch (failure: IllegalStateException) { println(failure.message) }
                val callback: () -> Nothing = { error("lambda") }
                try { callback() }
                catch (failure: IllegalStateException) { println(failure.message) }
                try { upperFailure<Nothing>() }
                catch (failure: IllegalStateException) { println(failure.message) }
                try { invokeFactory<Nothing> { error("lower") } }
                catch (failure: IllegalStateException) { println(failure.message) }
            }
            """, root: root, mode: .jvmClass, classpath: [library.path])
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let data: Data
            if mode == .jvmJar {
                let archive = try ZipArchive(data: Data(contentsOf: artifact))
                let entry = try #require(archive.entries.first { $0.name == "HelloKt.class" })
                data = Data(try archive.contents(of: entry))
            } else {
                data = try Data(contentsOf: artifact.appendingPathComponent("HelloKt.class"))
            }
            var reader = JVMClassReader(bytes: Array(data))
            let owner = try reader.read()
            #expect(owner.methods.contains { $0.name == "never" && $0.descriptor == "(Z)Ljava/lang/Void;" })
            #expect(owner.methods.contains { $0.name == "unitBlock" && $0.descriptor == "()V" })
            let execution = try java(["-cp", artifact.path + ":" + library.path, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "ok\n7\ntrue\ntrue\ntrue\nunit\nelvis\nbranch\nreturn\nthrow\ntail\nlambda\nupper\nlower\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func ownStdlibNothingReturnsExposeDedicatedExceptionConstructors() throws {
        let library = try ownStdlibLibrary()
        let archive = try ZipArchive(data: Data(contentsOf: library))
        let entry = try #require(archive.entries.first { $0.name == "kotlin/KotlinNothingValueException.class" })
        var reader = JVMClassReader(bytes: Array(try archive.contents(of: entry)))
        let owner = try reader.read()
        #expect(owner.superclass == "java/lang/RuntimeException")
        #expect(Set(owner.methods.filter { $0.name == "<init>" }.map(\.descriptor)) == Set([
            "()V", "(Ljava/lang/String;)V", "(Ljava/lang/String;Ljava/lang/Throwable;)V", "(Ljava/lang/Throwable;)V",
        ]))
        try withWorkspace { root in
            try """
            public class NothingExceptionConsumer {
                public static void main(String[] args) {
                    Throwable cause = new IllegalStateException("cause");
                    System.out.println(new kotlin.KotlinNothingValueException().getMessage() == null);
                    System.out.println(new kotlin.KotlinNothingValueException("message").getMessage());
                    kotlin.KotlinNothingValueException combined = new kotlin.KotlinNothingValueException("both", cause);
                    System.out.println(combined.getMessage()); System.out.println(combined.getCause() == cause);
                    kotlin.KotlinNothingValueException caused = new kotlin.KotlinNothingValueException(cause);
                    System.out.println(caused.getMessage()); System.out.println(caused.getCause() == cause);
                }
            }
            """.write(to: root.appendingPathComponent("NothingExceptionConsumer.java"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("javac", ["-classpath", library.path, "NothingExceptionConsumer.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let execution = try java(["-cp", root.path + ":" + library.path, "NothingExceptionConsumer"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "true\nmessage\nboth\ntrue\njava.lang.IllegalStateException: cause\ntrue\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func nullableNothingFunctionReturnsUseVoidDescriptorAndReturnNull() throws {
        let source = """
        fun absent(): Nothing? = null
        fun never(): Nothing = throw IllegalStateException("non-null")
        fun main() {
            println(absent())
            try { never() }
            catch (failure: IllegalStateException) { println(failure.message) }
        }
        """
        try withWorkspace { root in
            let input = root.appendingPathComponent("hello.kt")
            try source.write(to: input, atomically: true, encoding: .utf8)
            let artifact = root.appendingPathComponent("hello.jar")
            let options = CompilerOptions(
                moduleName: "JVMTest",
                inputs: [input.path],
                outputPath: artifact.path,
                emit: .jvmJar,
                target: .hostDefault(),
                includeJVMRuntime: true
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics.map(\.message))")

            let archive = try ZipArchive(data: Data(contentsOf: artifact))
            let generatedEntry = try #require(archive.entries.first { $0.name == "HelloKt.class" })
            var generatedReader = JVMClassReader(bytes: Array(try archive.contents(of: generatedEntry)))
            let generatedClass = try generatedReader.read()
            #expect(generatedClass.methods.contains { $0.name == "absent" && $0.descriptor == "()Ljava/lang/Void;" })
            #expect(generatedClass.methods.contains { $0.name == "never" && $0.descriptor == "()Ljava/lang/Void;" })

            let generated = try java(["-jar", artifact.path])
            #expect(generated.exitCode == 0)
            #expect(generated.stdout == "null\nnon-null\n")
            #expect(generated.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
            let referenceArtifact = root.appendingPathComponent("reference.jar")
            let referenceArchive = try ZipArchive(data: Data(contentsOf: referenceArtifact))
            let referenceEntry = try #require(referenceArchive.entries.first { $0.name == "HelloKt.class" })
            var referenceReader = JVMClassReader(bytes: Array(try referenceArchive.contents(of: referenceEntry)))
            let referenceClass = try referenceReader.read()
            #expect(referenceClass.methods.contains { $0.name == "absent" && $0.descriptor == "()Ljava/lang/Void;" })
            #expect(referenceClass.methods.contains { $0.name == "never" && $0.descriptor == "()Ljava/lang/Void;" })

            let reference = try java(["-jar", referenceArtifact.path])
            #expect(reference.exitCode == 0)
            #expect(reference.stdout == generated.stdout)
            #expect(reference.stderr.isEmpty)
        }
    }

    @Test(arguments: [
        "fun value(input: Nothing) {}; fun main() {}",
        "fun value(input: Nothing?) {}; fun main() { value(null) }",
        "val value: Nothing? = null; fun main() { println(value) }",
        "fun Nothing.value(): Int = 1; fun main() {}",
    ])
    func ownStdlibNothingReturnsKeepUnsupportedParameterAndPropertyBoundaries(source: String) throws {
        let library = try ownStdlibLibrary()
        try assertJVMDiagnostics(source, code: "KSWIFTK-JVM-0001", classpath: [library.path])
    }
}

extension JVMBackendTests {
    @Test
    func unitParametersAndArrayValuesUseJvmObjects() throws {
        try withWorkspace { root in
            let source = """
            fun accept(value: Unit): Int { return 42 }
            fun sameUnit(value: Unit): Boolean = value === Unit
            fun unitCount(vararg values: Unit): Int = values.size
            fun returnsUnit(): Unit = Unit
            fun main() {
                println(accept(Unit))
                println(sameUnit(Unit))
                val values: Array<Unit> = arrayOf(Unit, Unit)
                println(values.size)
                println(values[0] === Unit)
                println(values[1] === Unit)
                println(unitCount(Unit, Unit))
                returnsUnit()
            }
            """
            let runtime = try m11Runtime()
            let compiled = try compile(source, root: root, mode: .jvmJar)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")

            let artifact = root.appendingPathComponent("hello.jar")
            let candidate = try java(["-cp", artifact.path + ":" + runtime, "HelloKt"])
            let expected = "42\ntrue\n2\ntrue\ntrue\n2\n"
            #expect(candidate.stdout == expected)
            #expect(candidate.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(reference.stdout == candidate.stdout)
            #expect(reference.stderr.isEmpty)

            let bytecode = try javap(["-classpath", artifact.path + ":" + runtime, "-s", "-c", "HelloKt"])
            #expect(bytecode.stdout.contains("accept(kotlin.Unit);"))
            #expect(!bytecode.stdout.contains("accept(void);"))
            #expect(bytecode.stdout.contains("descriptor: (Lkotlin/Unit;)I"))
            #expect(bytecode.stdout.contains("descriptor: ([Lkotlin/Unit;)I"))
            #expect(bytecode.stdout.contains("void returnsUnit();\n    descriptor: ()V"))
            #expect(bytecode.stdout.contains("anewarray") && bytecode.stdout.contains("class kotlin/Unit"))
        }
    }

}
#endif
