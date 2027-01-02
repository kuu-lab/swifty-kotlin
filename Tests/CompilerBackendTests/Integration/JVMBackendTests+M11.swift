#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    func m11Runtime() throws -> String {
        let compiler = URL(fileURLWithPath: CommandRunner.resolveExecutable("kotlinc", fallback: "/usr/bin/kotlinc")).resolvingSymlinksInPath()
        let home = compiler.deletingLastPathComponent().deletingLastPathComponent()
        let lib = [home.appendingPathComponent("lib"), home.appendingPathComponent("libexec/lib")].first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("kotlin-reflect.jar").path) } ?? home.appendingPathComponent("lib")
        let paths = ["kotlin-stdlib.jar", "kotlin-reflect.jar"].map { lib.appendingPathComponent($0).path }
        for path in paths { try #require(FileManager.default.fileExists(atPath: path), "Missing official Kotlin runtime: \(path)") }
        return paths.joined(separator: ":")
    }
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func inputStreamUsesPhysicalLongAndLifecycleMethods(mode: EmitMode) throws {
        let source = """
            import java.io.ByteArrayInputStream
            import java.io.InputStream
            import kotlin.io.inputStream as stream

            class Tracking(bytes: ByteArray) : ByteArrayInputStream(bytes) {
                var requested: Long = 0L
                var closed: Boolean = false
                override fun skip(count: Long): Long {
                    requested = count
                    return super.skip(count)
                }
                override fun close() { closed = true }
            }

            fun main() {
                val actual = Tracking(byteArrayOf(10, 20, 30, 40))
                val base: InputStream = actual
                println(base.read())
                println(base.available())
                println(base.markSupported())
                base.mark(16)
                println(base.skip(1L))
                println(base.read())
                base.reset()
                println(base.read())
                println(base.skip(4294967296L))
                println(actual.requested)
                println(base.read())
                base.close()
                println(actual.closed)
                val bytes = byteArrayOf(7, 8)
                val bulk: InputStream = bytes.stream()
                val buffer = byteArrayOf(-1, -1, -1)
                println(bulk.read(buffer))
                println(buffer[0].toInt())
                println(buffer[1].toInt())
                val ranged: InputStream = bytes.stream()
                println(ranged.read(buffer, 2, 1))
                println(buffer[2].toInt())
            }
            """
        let expected = "10\n3\ntrue\n1\n30\n20\n2\n4294967296\n-1\ntrue\n2\n7\n8\n1\n7\n"
        try withWorkspace { root in
            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode,
                classpath: runtime.components(separatedBy: ":"), javaOptions: ["-Xverify:all"])
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let disassembly = try javap(["-p", "-c", "-classpath", artifact.path, "HelloKt"])
            try #require(disassembly.exitCode == 0, "\(disassembly.stderr)")
            for method in ["skip:(J)J", "mark:(I)V", "reset:()V", "markSupported:()Z", "read:()I", "read:([B)I", "read:([BII)I", "available:()I", "close:()V"] {
                #expect(disassembly.stdout.contains("java/io/InputStream.\(method)"))
            }
        }
    }


    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func outputStreamUsesPhysicalWriteAndLifecycleMethods(mode: EmitMode) throws {
        let source = """
            import java.io.OutputStream
            class Tracking : OutputStream() {
                var trace: Int = 0
                var flushed: Boolean = false
                var closed: Boolean = false
                override fun write(value: Int) { trace = trace * 10 + value }
                override fun flush() { flushed = true }
                override fun close() { closed = true }
                override fun toString(): String = "authored"
            }
            fun main() {
                val actual = Tracking()
                val base: OutputStream = actual
                base.write(1)
                base.write(byteArrayOf(2, 3))
                base.write(byteArrayOf(4, 5, 6), 1, 1)
                base.flush()
                base.close()
                println(actual.trace)
                println(actual.flushed)
                println(actual.closed)
                println(base.toString())
            }
            """
        let expected = "1235\ntrue\ntrue\nauthored\n"
        try withWorkspace { root in
            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode,
                classpath: runtime.components(separatedBy: ":"), javaOptions: ["-Xverify:all"])
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let disassembly = try javap(["-p", "-c", "-classpath", artifact.path, "HelloKt"])
            try #require(disassembly.exitCode == 0, "\(disassembly.stderr)")
            for method in ["write:(I)V", "write:([B)V", "write:([BII)V", "flush:()V", "close:()V"] {
                #expect(disassembly.stdout.contains("java/io/OutputStream.\(method)"))
            }
        }
    }

    func runM11(_ source: String, expected: String, mode: EmitMode = .jvmClass, root: URL, useOfficialClasspath: Bool = false) throws {
        let runtime = try m11Runtime()
        let classpath = useOfficialClasspath ? runtime.components(separatedBy: ":") : []
        let compiled = try compile(source, root: root, mode: mode, classpath: classpath)
        let diagnostics = compiled.1.map { diagnostic in
            let range = diagnostic.primaryRange.map { "\($0.start.offset)..<\($0.end.offset)" } ?? "unknown"
            return "\(range): \(diagnostic.message)"
        }
        try #require(compiled.0 == 0, "\(diagnostics)")
        let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
        let generated = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
        #expect(generated.stdout == expected)
        #expect(generated.stderr.isEmpty)
        _ = try jvmTool("kotlinc", ["-Xcontext-parameters", "hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
        let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
        #expect(reference.stdout == expected)
        #expect(reference.stderr.isEmpty)
    }


    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ordinaryGenericCallTrailingComma(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
                fun <T> consume(block: () -> T): T = block()
                fun <T> identity(value: T): T = value
                fun main() {
                    println(consume<Int,> { 1 })
                    println(identity<String,>("x"))
                    println(consume<List<Int>,> { listOf(2) }.size)
                }
                """, expected: "1\nx\n1\n", mode: mode, root: root, useOfficialClasspath: true)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func directGenericNullablePayloadCallableReference(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
                class Box<T>(val value: T) { fun get(): T = value }
                fun main() {
                    val f = Box<String?>::get
                    println(f(Box<String?>(null)))
                    println(f(Box<String?>("x")))
                }
                """, expected: "null\nx\n", mode: mode, root: root, useOfficialClasspath: true)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func qualifiedGenericNullablePayloadCallableReference(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
                class Outer { class Box<T>(val value: T) { fun get(): T = value } }
                fun main() {
                    val f = Outer.Box<String?>::get
                    println(f(Outer.Box<String?>("x")))
                }
                """, expected: "x\n", mode: mode, root: root, useOfficialClasspath: true)
        }
    }

    @Test
    func qualifiedGenericReferenceDoesNotTreatValueAsClassifier() throws {
        try withWorkspace { root in
            let source = """
                class Box<T>(val value: T) { fun get(): T = value }
                class Holder(val member: Box<String?>)
                fun main() {
                    val value = Holder(Box("x"))
                    val f = value.member<String?>::get
                    println(f)
                }
                """
            let classpath = try m11Runtime().components(separatedBy: ":")
            let result = try compile(source, root: root, mode: .jvmJar, classpath: classpath)
            #expect(result.0 != 0)
            #expect(result.1.contains { $0.message.contains("Unresolved type 'member'") })
            #expect(!result.1.contains { $0.message.contains("Unsupported or invalid syntax") })
        }
    }

    @Test
    func m11JavaAndKotlinConsumersUseMetadataAndValueABI() throws {
        try withWorkspace { root in
            let source = """
            package abi
            typealias Count = Int
            typealias Values<T> = List<T>
            @Retention(AnnotationRetention.RUNTIME) annotation class Label(val text: String = "default")
            @Label("meter") @JvmInline value class Meter(val value: Count) {
                fun add(other: Meter): Meter = Meter(value + other.value)
            }
            @Label("box") class Box @Label("ctor") constructor(@Label("parameter") val meter: Meter)
            fun twice(m: Meter = Meter(5)): Meter = Meter(m.value * 2)
            class Nested { @JvmInline value class Code(val n: Int) }
            fun nested(v: Nested.Code): Nested.Code = v
            @JvmName("plusMeter") fun plus(a: Meter, b: Meter): Meter = Meter(a.value + b.value)
            """
            let result = try compile(source, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let runtime = try m11Runtime(), jar = root.appendingPathComponent("hello.jar").path
            try """
            import abi.*
            fun main() {
                val n: Count = 20; val values: Values<Count> = listOf(n)
                val m = Meter(values[0]); println(twice(m)); println(twice()); println(m.add(Meter(2)))
                println(plus(m, Meter(3))); println(Box(m).meter.value); println(nested(Nested.Code(9)).n)
                println(Meter::class.isValue); println(Meter::class.constructors.first().call(7))
                println(Box::class.annotations.filterIsInstance<Label>().first().text)
                println(Box::class.constructors.first().annotations.filterIsInstance<Label>().first().text)
                println(Box::class.constructors.first().parameters[0].annotations.filterIsInstance<Label>().first().text)
                println(Label::class.constructors.first().callBy(emptyMap()).text)
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", jar + ":" + runtime, "-d", "consumer.jar"], root: root)
            let consumer = root.appendingPathComponent("consumer.jar").path
            for cp in [consumer + ":" + jar + ":" + runtime, runtime + ":" + jar + ":" + consumer] {
                #expect(try java(["-cp", cp, "ConsumerKt"]).stdout == "Meter(value=40)\nMeter(value=10)\nMeter(value=22)\nMeter(value=23)\n20\n9\ntrue\nMeter(value=7)\nbox\nctor\nparameter\ndefault\n")
            }
            try """
            public class JavaConsumer {
                public static void main(String[] args) throws Exception {
                    System.out.println(abi.Box.class.getAnnotation(abi.Label.class).text());
                    Class<?> meter = abi.Meter.class;
                    Object boxed = meter.getMethod("box-impl", int.class).invoke(null, 7);
                    System.out.println(boxed);
                    System.out.println(meter.getMethod("unbox-impl").invoke(boxed));
                    System.out.println(abi.HelloKt.plusMeter(20, 3));
                    System.out.println(meter.getMethod("equals-impl0", int.class, int.class).invoke(null, 4, 4));
                }
            }
            """.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar + ":" + runtime, "JavaConsumer.java"], root: root)
            #expect(try java(["-cp", root.path + ":" + jar + ":" + runtime, "JavaConsumer"]).stdout == "box\nMeter(value=7)\n7\n23\ntrue\n")
        }
    }

    @Test
    func m11RetentionTargetsParametersAndConstantValues() throws {
        try withWorkspace { root in
            let result = try compile("""
            package attrs
            import kotlin.reflect.KClass
            @Retention(AnnotationRetention.RUNTIME)
            @Target(AnnotationTarget.CLASS, AnnotationTarget.VALUE_PARAMETER, AnnotationTarget.FIELD, AnnotationTarget.PROPERTY_GETTER, AnnotationTarget.PROPERTY_SETTER, AnnotationTarget.CONSTRUCTOR)
            annotation class Mark(val n: Int = 1)
            @Target(AnnotationTarget.FIELD) annotation class FieldOnly
            @Retention(AnnotationRetention.BINARY) annotation class Binary
            @Retention(AnnotationRetention.SOURCE) annotation class Source
            annotation class Tags(vararg val names: String)
            @FieldOnly const val NUMBER: Int = 6 * 7
            object Constants { const val TEXT: String = "const" }
            @Binary @Source @Mark(NUMBER) class Box @Mark(8) constructor(@param:Mark(2) @field:Mark(3) @get:Mark(4) @set:Mark(5) @setparam:Mark(6) var value: Int)
            fun tagged(@Mark(7) n: Int): Int = n
            fun String.ext(@Mark(9) n: Int): Int = n
            """, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path, runtime = try m11Runtime()
            try """
            import attrs.*
            @Tags("a", "b") class FromKotlin
            fun main() {
                println(NUMBER); println(Constants.TEXT)
                println(Box::class.constructors.first().annotations.filterIsInstance<Mark>().first().n)
                println(Box::class.constructors.first().parameters[0].annotations.filterIsInstance<Mark>().first().n)
                println(::tagged.parameters[0].annotations.filterIsInstance<Mark>().first().n)
                println(String::ext.parameters[1].annotations.filterIsInstance<Mark>().first().n)
                println(FromKotlin::class.annotations.filterIsInstance<Tags>().first().names.size)
                println(Mark::class.annotations.filterIsInstance<kotlin.annotation.Retention>().first().value)
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", jar + ":" + runtime, "-d", "consumer.jar"], root: root)
            #expect(try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + jar + ":" + runtime, "ConsumerKt"]).stdout == "42\nconst\n8\n2\n7\n9\n2\nRUNTIME\n")
            try """
            public class Attributes {
                public static void main(String[] args) throws Exception {
                    System.out.println(attrs.Box.class.getAnnotation(attrs.Mark.class).n());
                    System.out.println(attrs.Box.class.getAnnotation(attrs.Binary.class) == null);
                    System.out.println(attrs.Box.class.getAnnotation(attrs.Source.class) == null);
                    System.out.println(attrs.Box.class.getDeclaredField("value").getAnnotation(attrs.Mark.class).n());
                    System.out.println(attrs.Box.class.getMethod("getValue").getAnnotation(attrs.Mark.class).n());
                    System.out.println(attrs.Box.class.getMethod("setValue", int.class).getAnnotation(attrs.Mark.class).n());
                    System.out.println(((attrs.Mark)attrs.Box.class.getMethod("setValue", int.class).getParameterAnnotations()[0][0]).n());
                    System.out.println(((attrs.Mark)attrs.HelloKt.class.getMethod("ext", String.class, int.class).getParameterAnnotations()[1][0]).n());
                    System.out.println(attrs.Mark.class.getAnnotation(kotlin.annotation.Target.class).allowedTargets().length);
                    System.out.println(attrs.HelloKt.class.getField("NUMBER").isAnnotationPresent(attrs.FieldOnly.class));
                    System.out.println(attrs.HelloKt.NUMBER);
                    System.out.println(attrs.Constants.TEXT);
                }
            }
            """.write(to: root.appendingPathComponent("Attributes.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar + ":" + runtime, "Attributes.java"], root: root)
            #expect(try java(["-cp", root.path + ":" + jar + ":" + runtime, "Attributes"]).stdout == "42\ntrue\ntrue\n3\n4\n5\n6\n9\n6\ntrue\n42\nconst\n")
            let bytecode = try jvmTool("javap", ["-v", "-cp", jar, "attrs.Box"], root: root).stdout
            #expect(bytecode.contains("RuntimeInvisibleAnnotations"))
            #expect(!bytecode.contains("attrs.Source"))
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func qualifiedOuterNullableGenericCallableReference(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
                class Outer { class Box<T>(val value: T) }
                fun Outer.Box<String>?.read(): String = this?.value ?: "none"
                fun main() {
                    val ref = Outer.Box<String>?::read
                    println(ref(Outer.Box("x")))
                    println(ref(null))
                }
                """, expected: "x\nnone\n", mode: mode, root: root, useOfficialClasspath: true)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func directOuterNullableGenericCallableReference(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
                class Box<T>(val value: T)
                fun Box<String>?.read(): String = this?.value ?: "none"
                fun main() {
                    val get = Box<String>?::read
                    println(get(Box("x")))
                    println(get(null))
                }
                """, expected: "x\nnone\n", mode: mode, root: root, useOfficialClasspath: true)
        }
    }

    @Test(arguments: [
        "@file:JvmName(\"bad.name\")\nfun main() {}",
        "annotation class Number(val n: Int); fun bad(@Number(\"wrong\") n: Int): Int = n",
        "annotation class Number(val n: Int); fun bad(@Number(4294967296) n: Int): Int = n",
        "@JvmName(\"second\") fun first(): Int = 1; fun second(): Int = 2"
    ])
    func m11UnsupportedShapesFailBeforeEmission(source: String) throws {
        try assertJVMDiagnostics(source, outputShouldBeAbsent: true)
    }
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func readerUsesPhysicalOverloadsAndLifecycleMethods(mode: EmitMode) throws {
        let source = """
            import java.io.Reader

            class TrackingReader : Reader() {
                var requested: Long = 0L
                var marked: Int = 0
                var resets: Int = 0
                var closes: Int = 0
                override fun read(buffer: CharArray): Int { buffer[0] = 'F'; return 1 }
                override fun read(buffer: CharArray, offset: Int, length: Int): Int {
                    if (length == 0) return 0
                    buffer[offset] = 'R'
                    return 1
                }
                override fun read(): Int = -1
                override fun skip(count: Long): Long { requested = count; return count }
                override fun ready(): Boolean = true
                override fun markSupported(): Boolean = true
                override fun mark(count: Int) { marked = count }
                override fun reset() { resets += 1 }
                override fun close() { closes += 1 }
            }

            fun main() {
                val actual = TrackingReader()
                val reader: Reader = actual
                val buffer = charArrayOf('x', 'y', 'z')
                println(reader.read(buffer))
                println(reader.read(buffer, 1, 1))
                println(buffer[0])
                println(buffer[1])
                println(reader.read(buffer, 3, 0))
                println(reader.read())
                println(reader.skip(4294967297L))
                println(actual.requested)
                println(reader.ready())
                println(reader.markSupported())
                reader.mark(7)
                reader.reset()
                reader.close()
                println(actual.marked)
                println(actual.resets)
                println(actual.closes)
            }
            """
        let expected = "1\n1\nF\nR\n0\n-1\n4294967297\n4294967297\ntrue\ntrue\n7\n1\n1\n"
        try withWorkspace { root in
            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode,
                classpath: runtime.components(separatedBy: ":"), javaOptions: ["-Xverify:all"])
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let disassembly = try javap(["-p", "-c", "-classpath", artifact.path, "HelloKt"])
            try #require(disassembly.exitCode == 0, "\(disassembly.stderr)")
            for method in ["read:([C)I", "read:([CII)I", "read:()I", "skip:(J)J", "ready:()Z",
                           "markSupported:()Z", "mark:(I)V", "reset:()V", "close:()V"] {
                #expect(disassembly.stdout.contains("java/io/Reader.\(method)"))
            }
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func byteArrayOutputStreamUsesPhysicalConstructorsAndVirtualLifecycle(mode: EmitMode) throws {
        let consumer = #"""
            package baosprobe
            import java.io.OutputStream
            import java.io.ByteArrayOutputStream
            fun empty(): ByteArrayOutputStream = ByteArrayOutputStream()
            fun sized(size: Int): ByteArrayOutputStream = ByteArrayOutputStream(size)
            fun write(out: OutputStream, value: Int) { out.write(value) }
            fun range(out: OutputStream, bytes: ByteArray, off: Int, len: Int) { out.write(bytes, off, len) }
            fun snapshot(out: ByteArrayOutputStream): ByteArray = out.toByteArray()
            fun size(out: ByteArrayOutputStream): Int = out.size()
            fun reset(out: ByteArrayOutputStream) { out.reset() }
            fun description(out: ByteArrayOutputStream): String = out.toString()
            """#
        let driver = #"""
            package baosprobe;
            import java.io.ByteArrayOutputStream;
            import java.util.Arrays;
            public final class Probe {
                public static void main(String[] args) {
                    ByteArrayOutputStream a=ByteArrayOutputProbeKt.empty();
                    ByteArrayOutputStream b=ByteArrayOutputProbeKt.sized(1);
                    System.out.println(ByteArrayOutputProbeKt.size(a)+":"+ByteArrayOutputProbeKt.size(b));
                    ByteArrayOutputProbeKt.write(a,65); ByteArrayOutputProbeKt.range(a,new byte[]{66,67,68},0,2);
                    byte[] first=ByteArrayOutputProbeKt.snapshot(a);
                    ByteArrayOutputProbeKt.write(a,68);
                    System.out.println(Arrays.toString(first)+":"+Arrays.toString(ByteArrayOutputProbeKt.snapshot(a)));
                    System.out.println(ByteArrayOutputProbeKt.description(a)+":"+ByteArrayOutputProbeKt.size(a));
                    ByteArrayOutputProbeKt.reset(a);
                    System.out.println(Arrays.toString(first)+":"+ByteArrayOutputProbeKt.size(a)+":"+ByteArrayOutputProbeKt.description(a));
                    ByteArrayOutputProbeKt.write(a,69);
                    System.out.println(ByteArrayOutputProbeKt.description(a));
                    try { ByteArrayOutputProbeKt.sized(-1); throw new AssertionError(); }
                    catch (IllegalArgumentException expected) { System.out.println("negative"); }
                }
            }
            """#
        let authored = #"""
            package baosprobe
            import java.io.ByteArrayOutputStream
            import java.io.OutputStream
            class LocalBytes : ByteArrayOutputStream(1) {
                override fun toString(): String = "authored"
            }
            fun authoredCreate(): ByteArrayOutputStream = LocalBytes()
            fun authoredDescription(out: ByteArrayOutputStream): String = out.toString()
            fun baseDescription(out: OutputStream): String = out.toString()
            """#
        let authoredDriver = #"""
            package baosprobe;
            import java.io.ByteArrayOutputStream;
            public final class AuthoredProbe {
                public static void main(String[] args) {
                    ByteArrayOutputStream out=AuthoredKt.authoredCreate();
                    System.out.println(AuthoredKt.authoredDescription(out)+":"+AuthoredKt.baseDescription(out));
                }
            }
            """#
        let fixtures = [
            ("ByteArrayOutputProbe", consumer, "Probe", driver,
             "0:0\n[65, 66, 67]:[65, 66, 67, 68]\nABCD:4\n[65, 66, 67]:0:\nE\nnegative\n"),
            ("Authored", authored, "AuthoredProbe", authoredDriver, "authored:authored\n"),
        ]
        for (name, source, javaName, javaSource, expected) in fixtures {
            try withWorkspace { root in
                let runtime = try m11Runtime().components(separatedBy: ":")
                let sourceName = name + ".kt"
                try source.write(to: root.appendingPathComponent(sourceName), atomically: true, encoding: .utf8)
                let reference = root.appendingPathComponent("reference.jar")
                let referenceBuild = try jvmTool("kotlinc", [sourceName, "-d", reference.path], root: root)
                try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
                let driverFile = root.appendingPathComponent(javaName + ".java")
                try javaSource.write(to: driverFile, atomically: true, encoding: .utf8)
                let javaOutput = root.appendingPathComponent("java")
                try FileManager.default.createDirectory(at: javaOutput, withIntermediateDirectories: true)
                let javaBuild = try javac(["-cp", ([reference.path] + runtime).joined(separator: ":"),
                                          "-d", javaOutput.path, driverFile.path])
                try #require(javaBuild.exitCode == 0, "\(javaBuild.stderr)")
                let referenceRun = try java(["-cp", ([reference.path, javaOutput.path] + runtime).joined(separator: ":"),
                                             "baosprobe." + javaName])
                #expect(referenceRun.stdout == expected)
                let (artifact, exit, diagnostics) = try m22Build(root: root, sources: [(sourceName, source)],
                    name: mode == .jvmJar ? "baos.jar" : "baos-classes", mode: mode, classpath: runtime)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                #expect(!diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
                let run = try java(["-cp", ([artifact.path, javaOutput.path] + runtime).joined(separator: ":"),
                                    "baosprobe." + javaName])
                #expect(run.stdout == referenceRun.stdout)
                #expect(run.stderr.isEmpty)
                let listing = try javap(["-p", "-c", "-classpath", artifact.path, "baosprobe." + name + "Kt"])
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                if name == "ByteArrayOutputProbe" {
                    for descriptor in ["ByteArrayOutputStream.\"<init>\":()V", "ByteArrayOutputStream.\"<init>\":(I)V",
                                       "ByteArrayOutputStream.toByteArray:()[B", "ByteArrayOutputStream.size:()I",
                                       "ByteArrayOutputStream.reset:()V", "ByteArrayOutputStream.toString:()Ljava/lang/String;",
                                       "OutputStream.write:(I)V", "OutputStream.write:([BII)V"] {
                        #expect(listing.stdout.contains("java/io/" + descriptor))
                    }
                } else {
                    let subclassListing = try javap(["-p", "-c", "-classpath", artifact.path, "baosprobe.LocalBytes"])
                    #expect(subclassListing.stdout.contains("extends java.io.ByteArrayOutputStream"))
                    #expect(subclassListing.stdout.contains("java/io/ByteArrayOutputStream.\"<init>\":(I)V"))
                    #expect(subclassListing.stdout.contains("public java.lang.String toString()"))
                }
            }
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func bufferedInputStreamUsesPhysicalConstructorsAndVirtualLifecycle(mode: EmitMode) throws {
        let consumer = #"""
            package bufferedprobe
            import java.io.InputStream
            import java.io.BufferedInputStream as Buffer
            import java.io.FilterInputStream
            fun defaultBuffer(input: InputStream): Buffer = Buffer(input)
            fun sizedBuffer(input: InputStream, size: Int): Buffer = Buffer(input, size)
            fun readOne(input: Buffer): Int = input.read()
            fun readRange(input: Buffer, bytes: ByteArray, offset: Int, length: Int): Int = input.read(bytes, offset, length)
            fun skip(input: Buffer, count: Long): Long = input.skip(count)
            fun available(input: Buffer): Int = input.available()
            fun mark(input: Buffer, count: Int) { input.mark(count) }
            fun reset(input: Buffer) { input.reset() }
            fun markSupported(input: Buffer): Boolean = input.markSupported()
            fun close(input: Buffer) { input.close() }
            fun asFilter(input: Buffer): FilterInputStream = input
            """#
        let driver = #"""
            package bufferedprobe;
            import java.io.*;
            public final class Probe {
              public static void main(String[] args) throws Exception {
                BufferedInputStream a=BufferedProbeKt.defaultBuffer(new ByteArrayInputStream(new byte[]{65,66,67}));
                BufferedInputStream b=BufferedProbeKt.sizedBuffer(new ByteArrayInputStream(new byte[]{10,20,30,40}),2);
                System.out.println(BufferedProbeKt.asFilter(a)==a);
                System.out.println(BufferedProbeKt.markSupported(b));
                BufferedProbeKt.mark(b,2);
                System.out.println(BufferedProbeKt.readOne(b));
                System.out.println(BufferedProbeKt.readOne(b));
                BufferedProbeKt.reset(b);
                System.out.println(BufferedProbeKt.readOne(b));
                System.out.println(BufferedProbeKt.skip(b,1L));
                byte[] buf=new byte[]{-1,-1,-1};
                System.out.println(BufferedProbeKt.readRange(b,buf,1,2)+":"+buf[0]+":"+buf[1]+":"+buf[2]);
                System.out.println(BufferedProbeKt.readOne(b)+":"+BufferedProbeKt.available(b));
                System.out.println(BufferedProbeKt.readOne(a));
                BufferedProbeKt.close(b);
                try { BufferedProbeKt.readOne(b); throw new AssertionError(); }
                catch (Exception expected) { if (!(expected instanceof IOException)) throw expected; System.out.println("closed"); }
                try { BufferedProbeKt.sizedBuffer(new ByteArrayInputStream(new byte[0]),0); throw new AssertionError(); }
                catch (IllegalArgumentException expected) { System.out.println("capacity"); }
              }
            }
            """#
        let authored = #"""
            package bufferedprobe
            import java.io.BufferedInputStream
            import java.io.InputStream
            class LocalBuffer(input: InputStream) : BufferedInputStream(input, 2) {
                override fun read(): Int = 91
                override fun close() {}
            }
            fun authored(input: InputStream): BufferedInputStream = LocalBuffer(input)
            fun bufferedRead(input: BufferedInputStream): Int = input.read()
            fun baseRead(input: InputStream): Int = input.read()
            """#
        let authoredDriver = #"""
            package bufferedprobe;
            import java.io.*;
            public final class AuthoredProbe {
              public static void main(String[] args) throws Exception {
                BufferedInputStream b=AuthoredKt.authored(new ByteArrayInputStream(new byte[]{1}));
                System.out.println(AuthoredKt.bufferedRead(b)+":"+AuthoredKt.baseRead(b));
              }
            }
            """#
        let fixtures = [
            ("BufferedProbe", consumer, "Probe", driver,
             "true\ntrue\n10\n20\n10\n1\n2:-1:30:40\n-1:0\n65\nclosed\ncapacity\n"),
            ("Authored", authored, "AuthoredProbe", authoredDriver, "91:91\n"),
        ]
        for (name, source, javaName, javaSource, expected) in fixtures {
            try withWorkspace { root in
                let runtime = try m11Runtime().components(separatedBy: ":")
                let sourceName = name + ".kt"
                try source.write(to: root.appendingPathComponent(sourceName), atomically: true, encoding: .utf8)
                let reference = root.appendingPathComponent("reference.jar")
                let referenceBuild = try jvmTool("kotlinc", [sourceName, "-d", reference.path], root: root)
                try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
                let driverFile = root.appendingPathComponent(javaName + ".java")
                try javaSource.write(to: driverFile, atomically: true, encoding: .utf8)
                let javaOutput = root.appendingPathComponent("java")
                try FileManager.default.createDirectory(at: javaOutput, withIntermediateDirectories: true)
                let javaBuild = try javac(["-cp", ([reference.path] + runtime).joined(separator: ":"),
                                          "-d", javaOutput.path, driverFile.path])
                try #require(javaBuild.exitCode == 0, "\(javaBuild.stderr)")
                let referenceRun = try java(["-cp", ([reference.path, javaOutput.path] + runtime).joined(separator: ":"),
                                             "bufferedprobe." + javaName])
                #expect(referenceRun.stdout == expected)
                let (artifact, exit, diagnostics) = try m22Build(root: root, sources: [(sourceName, source)],
                    name: mode == .jvmJar ? "buffered.jar" : "buffered-classes", mode: mode, classpath: runtime)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                #expect(!diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
                let run = try java(["-cp", ([artifact.path, javaOutput.path] + runtime).joined(separator: ":"),
                                    "bufferedprobe." + javaName])
                #expect(run.stdout == referenceRun.stdout)
                #expect(run.stderr.isEmpty)
                let listing = try javap(["-p", "-c", "-classpath", artifact.path, "bufferedprobe." + name + "Kt"])
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                if name == "BufferedProbe" {
                    for descriptor in ["BufferedInputStream.\"<init>\":(Ljava/io/InputStream;)V",
                                       "BufferedInputStream.\"<init>\":(Ljava/io/InputStream;I)V",
                                       "BufferedInputStream.read:()I", "BufferedInputStream.read:([BII)I",
                                       "BufferedInputStream.skip:(J)J", "BufferedInputStream.available:()I",
                                       "BufferedInputStream.mark:(I)V", "BufferedInputStream.reset:()V",
                                       "BufferedInputStream.markSupported:()Z", "BufferedInputStream.close:()V"] {
                        #expect(listing.stdout.contains("java/io/" + descriptor))
                    }
                } else {
                    let subclassListing = try javap(["-p", "-c", "-classpath", artifact.path, "bufferedprobe.LocalBuffer"])
                    #expect(subclassListing.stdout.contains("extends java.io.BufferedInputStream"))
                    #expect(subclassListing.stdout.contains("java/io/BufferedInputStream.\"<init>\":(Ljava/io/InputStream;I)V"))
                    #expect(subclassListing.stdout.contains("public int read()"))
                }
            }
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func writerUsesPhysicalOverloadsAndLifecycleMethods(mode: EmitMode) throws {
        let source = """
            import java.io.Writer

            class TrackingWriter : Writer() {
                var received: String = ""
                var ranges: Int = 0
                var flushes: Int = 0
                var closes: Int = 0
                override fun write(buffer: CharArray, offset: Int, length: Int) {
                    ranges += 1
                    for (index in offset until offset + length) {
                        received += buffer[index]
                    }
                }
                override fun flush() { flushes += 1 }
                override fun close() { closes += 1 }
            }

            fun main() {
                val actual = TrackingWriter()
                val writer: Writer = actual
                writer.write(65)
                writer.write(charArrayOf('B', 'C'))
                writer.write(charArrayOf('x', 'D', 'y'), 1, 1)
                writer.write("EF")
                writer.write("xGHx", 1, 2)
                writer.write(charArrayOf('I'), 1, 0)
                writer.flush()
                writer.close()
                println(actual.received)
                println(actual.ranges)
                println(actual.flushes)
                println(actual.closes)
            }
            """
        let expected = "ABCDEFGH\n6\n1\n1\n"
        try withWorkspace { root in
            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode,
                classpath: runtime.components(separatedBy: ":"), javaOptions: ["-Xverify:all"])
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let disassembly = try javap(["-p", "-c", "-classpath", artifact.path, "HelloKt"])
            try #require(disassembly.exitCode == 0, "\(disassembly.stderr)")
            for method in ["write:(I)V", "write:([C)V", "write:([CII)V", "write:(Ljava/lang/String;)V",
                           "write:(Ljava/lang/String;II)V", "flush:()V", "close:()V"] {
                #expect(disassembly.stdout.contains("java/io/Writer.\(method)"))
            }
        }
    }

    @Test(arguments: ["writer.write(1L)", "writer.write(charArrayOf('a'), 0L, 1)", "writer.write(true)"])
    func writerRejectsNonJDKOverloadArguments(call: String) throws {
        try assertJVMDiagnostics("""
            import java.io.Writer
            fun invalid(writer: Writer) { \(call) }
            """, outputShouldBeAbsent: true)
    }

}
#endif
