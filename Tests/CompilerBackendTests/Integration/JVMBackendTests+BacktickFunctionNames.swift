#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func backtickedJvmFunctionNamesPreserveTheirMethodName() throws {
        try withWorkspace { root in
            let jar = root.appendingPathComponent("hello.jar")
            try assertJVMOutputInWorkspace(
                """
            fun `hello world`(): Int = 42
            fun main() { println(`hello world`()) }
            """,
                root: root,
                expected: "42\n"
            )
            let archive = try ZipArchive(data: Data(contentsOf: jar))
            let entry = try #require(archive.entries.first { $0.name == "HelloKt.class" })
            var reader = JVMClassReader(bytes: try archive.contents(of: entry))
            let owner = try reader.read()
            #expect(owner.methods.contains { $0.name == "hello world" && $0.descriptor == "()I" })
        }
    }

    @Test(arguments: ["bad/name", "bad.name", "bad;name", "bad[name"])
    func rejectsBacktickedJvmFunctionNamesWithForbiddenSeparators(name: String) throws {
        let source = "fun `\(name)`(): Int = 7\nfun main() {}"
        try assertJVMDiagnostics(source, code: "KSWIFTK-JVM-0001", expectedExitCode: 1, outputShouldBeAbsent: true)
    }
}
#endif
