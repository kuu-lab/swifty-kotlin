#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionAggregatesUseLeanPlansAndMatchKotlin(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let source = #"""
            fun main() {
                println(listOf(127.toByte(), 1.toByte()).sum())
                println(listOf(32767.toShort(), 1.toShort()).sum())
                println(listOf(10, 20).sum())
                println(listOf(30L, 40L).sum())
                println(listOf(1.25f, 2.75f).sum())
                println(listOf(1.25, 2.75).sum())
                println(listOf(1u, 2u).sum())
                println(listOf(1uL, 2uL).sum())
                println(listOf(UByte.MAX_VALUE, 1.toUByte()).sum())
                println(listOf(UShort.MAX_VALUE, 1.toUShort()).sum())
                println(listOf(UInt.MAX_VALUE, 1u).sum())
                println(listOf(2, 4).average())
                println(emptyList<Double>().average().isNaN())
                println((5..1).average().isNaN())
                println(listOf(1, 2, 3).runningReduce { accumulator, element -> accumulator + element })
            }
            """#
            let compilation = try compile(
                source,
                root: root,
                mode: mode,
                classpath: runtime.components(separatedBy: ":")
            )
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")

            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let candidate = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            let expected = "128\n32768\n30\n70\n4.0\n4.0\n3\n3\n256\n65536\n0\n3.0\ntrue\ntrue\n[1, 3, 6]\n"
            #expect(candidate.stdout == expected)
            #expect(candidate.stderr.isEmpty)

            let referenceCompile = try jvmTool(
                "kotlinc",
                ["hello.kt", "-cp", runtime, "-d", "reference.jar"],
                root: root
            )
            try #require(referenceCompile.exitCode == 0, "\(referenceCompile.stderr)")
            let reference = try java([
                "-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime,
                "HelloKt",
            ])
            #expect(candidate.stdout == reference.stdout)
            #expect(reference.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func bundledStdlibCollectionAggregates(mode: EmitMode) throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")[0]
            let source = #"""
            fun main() {
                val values: Iterable<Int> = listOf(3, 1, 2)
                println(values.maxOrNull())
                println(values.minOrNull())
                println(values.count { it > 1 })
                val collection: Collection<Int> = listOf(3, 1, 2)
                println(collection.maxOrNull())
                println(collection.minOrNull())
                println(collection.count { it > 1 })
                println(emptyList<Int>().maxOrNull())
                println(emptyList<Int>().minOrNull())
                println(listOf("pear", "apple").maxOrNull())
                println(listOf("pear", "apple").minOrNull())
                println(listOf(3.5, 1.25).maxOrNull())
                println(listOf(3.5, 1.25).minOrNull())
                println(listOf(3.5f, 1.25f).maxOrNull())
                println(listOf(3.5f, 1.25f).minOrNull())
            }
            """#
            let compiled = try compile(source, root: root, mode: mode, classpath: [runtime])
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let app = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let candidate = try java(["-cp", app + ":" + runtime, "HelloKt"])

            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(candidate.stdout == reference.stdout)
            #expect(candidate.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func collectionArrayOperandsExpandElementsAndRemoveAllMatches(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("collectionArrayOperatorOverloads.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("collectionArrayOperatorOverloads.out"), encoding: .utf8)
        try withWorkspace { root in
            let library = try ownStdlibRuntime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode, classpath: [library.path], useJarLauncher: false)
            _ = try jvmTool("kotlinc", ["hello.kt", "-d", "official.jar"], root: root)
            let foreign = try java(["-Xverify:all", "-cp", root.appendingPathComponent("official.jar").path + ":" + library.path, "HelloKt"])
            #expect(foreign.stdout == expected)
            #expect(foreign.stderr.isEmpty)
        }
    }
}
#endif
