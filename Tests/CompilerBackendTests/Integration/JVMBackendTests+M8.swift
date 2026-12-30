#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func namedCompanionMetadataAndRelocatedFieldsShareTheSamePlan() throws {
        let source = """
        class Box {
            class Nested
            companion object Named {
                const val LIMIT = 4
                val plain: Int = 8
                @JvmStatic fun inc(n: Int): Int = n + LIMIT
            }
        }
        interface Face {
            companion object Meta {
                const val LIMIT = 6
                val plain: Int = 10
            }
        }
        fun main() {
            println(Box.LIMIT)
            println(Box.Named.plain)
            println(Box.inc(2))
            println(Face.LIMIT)
            println(Face.Meta.plain)
        }
        """
        try withWorkspace { root in
            let runtime = try m11Runtime()
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let compiled = try compile(source, root: root, mode: mode)
                try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
                let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
                let execution = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == "4\n8\n6\n6\n10\n")
                for (owner, companion) in [("Box", "Named"), ("Face", "Meta")] {
                    let info = try jvmTool("javap", ["-v", "-p", "-classpath", artifact, owner], root: root)
                    #expect(info.exitCode == 0, "\(info.stderr)")
                    #expect(info.stdout.contains("public static final " + owner + "$" + companion + " " + companion + ";"))
                    #expect(info.stdout.contains("public static final int LIMIT;"))
                    #expect(info.stdout.contains("d2=[") && info.stdout.contains("\""+companion+"\""))
                    let singleton = try jvmTool("javap", ["-p", "-classpath", artifact, owner + "$" + companion], root: root)
                    #expect(singleton.exitCode == 0, "\(singleton.stderr)")
                    #expect(singleton.stdout.contains("int getPlain()"))
                }
            }
        }
    }







    @Test
    func nominalKindsAreUsableFromJavaAndOfficialKotlin() throws {
        try withWorkspace { root in
            let result = try compile("""
            package api
            object Globals { var count = 40; fun next(): Int { count++; return count } }
            class Factory private constructor(val value: Int) {
                companion object Named { fun create(value: Int): Factory = Factory(value) }
            }
            data class Record(val value: Int, var name: String)
            data class Generic<T>(val value: T)
            enum class Mode(val code: Int) { FIRST(20), SECOND(22) }
            sealed class Shape {
                data class Value(val value: Int): Shape()
                object Empty: Shape()
            }
            """, root: root, mode: .jvmJar)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }
            let jar = root.appendingPathComponent("hello.jar").path
            try """
            import api.*;
            public class JavaConsumer {
                public static void main(String[] args) {
                    System.out.println(Globals.INSTANCE.next());
                    System.out.println(Factory.Named.create(42).getValue());
                    api.Record record = new api.Record(21, "left");
                    System.out.println(record.copy(42, "right"));
                    System.out.println(record.component1());
                    System.out.println(new Generic<String>("generic").copy("copied").getValue());
                    System.out.println(Mode.valueOf("SECOND").getCode());
                    System.out.println(Mode.values().length);
                    System.out.println(Mode.getEntries().get(0).name());
                    System.out.println(new Shape.Value(42).getValue());
                    System.out.println(Shape.Empty.INSTANCE == Shape.Empty.INSTANCE);
                }
            }
            """.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar, "JavaConsumer.java"], root: root)
            #expect(try java(["-cp", root.path + ":" + jar, "JavaConsumer"]).stdout == "41\n42\nRecord(value=42, name=right)\n21\ncopied\n22\n2\nFIRST\n42\ntrue\n")
            try """
            package consumer
            import api.*
            fun size(shape: Shape): Int = when (shape) {
                is Shape.Value -> shape.value
                Shape.Empty -> 0
            }
            fun main() {
                println(Globals.next())
                println(Factory.create(42).value)
                val record = Record(21, "left")
                println(record.copy(name = "right"))
                val (value, name) = record
                println(value); println(name)
                println(Generic("generic").copy().value)
                println(Mode.valueOf("SECOND").code)
                println(Mode.values().size)
                println(Mode.entries[0].name)
                println(size(Shape.Value(42)))
                println(size(Shape.Empty))
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Consumer.kt", "-cp", jar, "-include-runtime", "-d", "consumer.jar"], root: root)
            let consumer = root.appendingPathComponent("consumer.jar").path
            for classpath in [consumer + ":" + jar, jar + ":" + consumer] {
                #expect(try java(["-cp", classpath, "consumer.ConsumerKt"]).stdout == "41\n42\nRecord(value=21, name=right)\n21\nleft\ngeneric\n22\n2\nFIRST\n42\n0\n")
            }
        }
    }

    @Test
    func enumSecondaryConstructorInvalidDelegationIsRejectedBySema() throws {
        try withWorkspace { root in
            let output = root.appendingPathComponent("hello.jar"), previous = Data("previous jar".utf8)
            try previous.write(to: output)
            let result = try compile("""
            enum class Broken(val code: Int) {
                VALUE;
                constructor() : this("wrong")
            }
            fun main() {}
            """, root: root, mode: .jvmJar)
            #expect(result.0 == 1)
            #expect(result.1.contains { $0.code == "KSWIFTK-SEMA-0473" })
            #expect(!result.1.contains { $0.code == "KSWIFTK-JVM-0001" && $0.message.contains("enum secondary constructors") })
            #expect(try Data(contentsOf: output) == previous)
        }
    }

    @Test(arguments: [
        "package kotlin.jvm.internal\nclass DefaultConstructorMarker; sealed class Base; fun main() {}",
        "data class Bad(vararg val values: Int); fun main() {}",
        "sealed class Base; fun main() { Base() }",
        "enum class E { A }; fun main() { E() }",
        "object Singleton; fun main() { Singleton() }",
        "data class Point(val x: Int); fun main() { Point(1).copy(missing = 2) }",
        "sealed class Shape { object Empty: Shape(); class Full: Shape() }; fun value(s: Shape): Int = when(s) { Shape.Empty -> 0 }",
    ])
    func unsupportedOrInvalidM8ProgramsPreserveOutput(source: String) throws {
        try assertJVMDiagnostics(source, expectedExitCode: 1, forbidICE: true, preserveExistingOutput: true, mode: .jvmJar)
    }
}
#endif
