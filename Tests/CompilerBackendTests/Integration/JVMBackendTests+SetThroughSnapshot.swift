#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func setOperatorsRetainSetTypeAndIterationOrder(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("setOperatorOverloads.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("setOperatorOverloads.out"), encoding: .utf8)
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

extension JVMBackendTests {
    @Test func emitsGenericSignatureWhenClassReferencesOutgrowTheScanBuffer() throws {
        try withWorkspace { root in
            let result = try compile(
                "fun identity(values: List<String>): List<String> = values", root: root, mode: .jvmClass
            )
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let classFile = root.appendingPathComponent("classes/HelloKt.class")
            var reader = JVMClassReader(bytes: Array(try Data(contentsOf: classFile)))
            let info = try reader.read()
            let signature = try #require(info.methods.first { $0.name == "identity" }?.genericSignature)
            #expect(signature.contains("Ljava/util/List<"))
            #expect(LeanSignatureClassRefsPlanner.classReferences(in: signature) == ["java/util/List", "java/lang/String"])

            let bytes = signature.utf8.map(UInt64.init)
            let output = try #require(LeanParser.signatureClassRefs([UInt64(bytes.count)] + bytes, outputCapacity: 1))
            #expect(output.count > 1)
        }
    }
}

extension JVMBackendTests {
    @Test
    func snapshotCollectionOperationsLinkPrecompiledKotlin() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
                fun main() {
                    val values = listOf(4, 9)
                    println(values.getOrNull(-1))
                    println(values.getOrNull(1))
                    println(values.getOrNull(2))
                    val nullable: Iterable<String?> = listOf("task", null)
                    println(null in nullable)
                    println("absent" in nullable)
                    val ids = values.toIntArray()
                    println((ids + 16).joinToString())
                    println((ids + intArrayOf(16, 25)).joinToString())
                    println(ids.joinToString())
                }
                """
            try source.write(to: root.appendingPathComponent("Main.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Main.kt", "-d", "precompiled.jar"], root: root)
            let consumer = root.appendingPathComponent("precompiled.jar")
            let run = try java(["-Xverify:all", "-cp", consumer.path + ":" + stdlib.path, "MainKt"])
            #expect(run.stdout == "null\n9\nnull\ntrue\nfalse\n4, 9, 16\n4, 9, 16, 25\n4, 9\n")
        }
    }
}
#endif
