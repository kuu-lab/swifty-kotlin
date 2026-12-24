#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func setOperatorsRetainSetTypeAndIterationOrder() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("setOperatorOverloads.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("setOperatorOverloads.out"), encoding: .utf8)
        try withWorkspace { root in
            let library = try ownStdlibRuntime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmClass, classpath: [library.path], useJarLauncher: false)
            _ = try jvmTool("kotlinc", ["hello.kt", "-d", "official.jar"], root: root)
            let foreign = try java(["-Xverify:all", "-cp", root.appendingPathComponent("official.jar").path + ":" + library.path, "HelloKt"])
            #expect(foreign.stdout == expected)
            #expect(foreign.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test func emitsGenericSignatureWithListAndStringClassReferences() throws {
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
        }
    }
}

#endif
