#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func byteArrayDecodeToStringLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                println(byteArrayOf(65, -29, -127, -126).decodeToString())
                println(byteArrayOf(-61, 40).decodeToString())
                println(byteArrayOf().decodeToString().length)
                println("Aあ".encodeToByteArray().contentToString())
                println("".encodeToByteArray().size)
            }
            """
            try source.write(to: root.appendingPathComponent("Decode.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Decode.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "DecodeKt"])
            #expect(run.stdout == "Aあ\n�(\n0\n[65, -29, -127, -126]\n0\n")

            try assertJVMOutputInWorkspace(source, root: root, expected: run.stdout, moduleName: "M22", inputName: "Decode.kt", classpath: [stdlib.path], mainClass: "DecodeKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}
#endif
