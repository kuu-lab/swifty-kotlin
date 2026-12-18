#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func platformRandomAdaptersPreserveStreamsAndIdentity() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let source = """
            import java.util.Random as JavaRandom
            import kotlin.random.Random
            import kotlin.random.asJavaRandom
            import kotlin.random.asKotlinRandom

            fun main() {
                val java = JavaRandom(42L)
                val fromJava = java.asKotlinRandom()
                println(fromJava.asJavaRandom() === java)
                println(fromJava.nextInt(37))
                println(fromJava.nextLong())
                println(fromJava.nextDouble())
                val bytes = ByteArray(5)
                println(fromJava.nextBytes(bytes) === bytes)
                for (byte in bytes) println(byte.toInt())
                println(java.nextInt())

                val kotlin = Random(42)
                val fromKotlin = kotlin.asJavaRandom()
                println(fromKotlin.asKotlinRandom() === kotlin)
                println(fromKotlin.nextInt(37))
                println(fromKotlin.nextBoolean())
                fromKotlin.nextBytes(bytes)
                for (byte in bytes) println(byte.toInt())
                println(kotlin.nextInt())
                try {
                    fromKotlin.setSeed(0L)
                } catch (_: UnsupportedOperationException) {
                    println("fixed seed")
                }
            }
            """
            let file = "PlatformRandomProbe.kt"
            try source.write(to: root.appendingPathComponent(file), atomically: true, encoding: .utf8)
            let artifact = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", [file, "-d", artifact.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-Xverify:all", "-cp", artifact.path + ":" + official, "PlatformRandomProbeKt"])
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let precompiled = try java(["-Xverify:all", "-cp", artifact.path + ":" + own.path, "PlatformRandomProbeKt"])
            #expect(precompiled.exitCode == 0, "\(precompiled.stderr)")
            #expect(precompiled.stdout == reference.stdout)

            try assertJVMAppOutput(root: root, sources: [(file, source)], name: "candidate.jar", mode: .jvmJar, classpath: [own.path], mainClass: "PlatformRandomProbeKt", expected: reference.stdout)
        }
    }
}

extension JVMBackendTests {
    @Test
    func overrideDiagnosticsOnlyCheckSourceDeclarations() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package views;
            public class ParentView {
                public int getDirection() { return 1; }
                public void setDirection(int direction) {}
            }
            """.write(to: root.appendingPathComponent("ParentView.java"), atomically: true, encoding: .utf8)
            try """
            package views
            @JvmInline value class Direction(val code: Int)
            class ChildView : ParentView() {
                val direction: Direction get() = Direction(4)
                fun label(): String = "child"
            }
            """.write(to: root.appendingPathComponent("ChildView.kt"), atomically: true, encoding: .utf8)
            let javac = try jvmTool("javac", ["--release", "8", "-d", "parent", "ParentView.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let parent = root.appendingPathComponent("parent").path
            let child = root.appendingPathComponent("child.jar").path
            let kotlinc = try jvmTool("kotlinc", ["ChildView.kt", "-classpath", parent, "-d", child], root: root)
            try #require(kotlinc.exitCode == 0, "\(kotlinc.stderr)")
            let classpath = [parent, child, library.path]
            let source = """
            import views.ChildView
            fun main() { println(ChildView().label()) }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "child\n")
            let invalid = """
            import views.ParentView
            class Invalid : ParentView() {
                override fun missing(): String = "no matching member"
            }
            """
            let (_, failure, errors) = try m22Build(
                root: root, sources: [("Bad.kt", invalid)], name: "bad.jar", classpath: classpath
            )
            #expect(failure != 0)
            #expect(errors.contains { $0.code == "KSWIFTK-SEMA-OVERRIDE-NOTHING" })
        }
    }
}
#endif
