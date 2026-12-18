#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func interfaceDefaultForwardersHandleDiamondPrivateAndAbstractMethods() throws {
        try withWorkspace { root in
            let result = try compile("""
            interface Base {
                fun pick() = "base"
                fun again() = "base again"
                private fun hidden() = "private"
                fun reveal() = hidden()
            }
            interface Left : Base
            interface Right : Base { override fun pick() = "right" }
            class Diamond : Left, Right
            class Redundant : Base, Right

            interface AbstractAgain : Base { override fun again(): String }
            abstract class Pending : AbstractAgain
            class Complete : Pending() { override fun again() = "complete" }

            fun main() {
                println(Diamond().pick())
                println(Redundant().pick())
                println(Diamond().reveal())
                println(Complete().again())
            }
            """, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")

            let jar = root.appendingPathComponent("hello.jar")
            for name in ["Diamond", "Redundant"] {
                let generated = try jvmTool("javap", ["-p", "-c", "-classpath", jar.path, name], root: root)
                try #require(generated.exitCode == 0, "\(generated.stderr)")
                #expect(generated.stdout.contains("InterfaceMethod Right.pick:"))
                #expect(!generated.stdout.contains("InterfaceMethod Base.pick:"))
                #expect(!generated.stdout.contains("hidden("))
            }
            let pending = try jvmTool("javap", ["-p", "-c", "-classpath", jar.path, "Pending"], root: root)
            try #require(pending.exitCode == 0, "\(pending.stderr)")
            #expect(!pending.stdout.contains("again("))
            #expect(!pending.stdout.contains("hidden("))

            let execution = try java(["-jar", jar.path])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "right\nright\nprivate\ncomplete\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func jvmIntrinsicsStringPlusLinksForPrecompiledConsumers() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.jvm.internal.Intrinsics;

            public final class Driver {
                public static void main(String[] args) {
                    System.out.println(Intrinsics.stringPlus("file:", 42));
                    System.out.println(Intrinsics.stringPlus(null, null));
                    System.out.println(Intrinsics.stringPlus("file:", new Object() {
                        @Override public String toString() { return "name"; }
                    }));
                }
            }
            """.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            let official = try m11Runtime()
            let compiled = try jvmTool("javac", ["-cp", official, "Driver.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + library.path, "Driver"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "file:42\nnullnull\nfile:name\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func inverseBranchEmitsComplementaryOpcodeOrRejectsWithoutWriting() throws {
        let inverses: [UInt8] = [
            0x9A, 0x99, 0x9C, 0x9B, 0x9E, 0x9D, 0xA0, 0x9F,
            0xA2, 0xA1, 0xA4, 0xA3, 0xA6, 0xA5,
        ]
        for opcode in UInt8.min...UInt8.max {
            var assembler = JVMAssembler()
            if (0x99...0xA6).contains(opcode) {
                try assembler.branch(opcode, to: 42)
                assembler.mark(42)
                assembler.code.u1(0xB1)
                let bytes = try assembler.finish()
                #expect(Array(bytes) == [inverses[Int(opcode) - 0x99], 0, 8, 0xC8, 0, 0, 0, 5, 0xB1])
            } else {
                do {
                    try assembler.branch(opcode, to: 42)
                    Issue.record("Unexpectedly accepted opcode \(opcode)")
                } catch {
                    #expect(String(describing: error) == "Unsupported JVM conditional opcode.")
                }
                #expect(assembler.code.data.isEmpty)
                #expect(assembler.frames.isEmpty)
            }
        }
    }
}
#endif
