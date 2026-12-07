#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jvmFileNameAndArgumentMainPreserveLauncherArguments() throws {
        try withWorkspace { root in
            let artifact = root.appendingPathComponent("hello.jar")
            try assertJVMOutputInWorkspace(
                """
            @file:JvmName("NamedLauncher")

            fun main(args: Array<String>) { println(args[0]); println(args.size) }
            """,
                root: root,
                expected: "first\n2\n",
                programArguments: ["first", "second"]
            )
            let archive = try ZipArchive(data: Data(contentsOf: artifact))
            #expect(archive.entries.contains { $0.name == "NamedLauncher.class" })
        }
    }

    @Test
    func fileSuppressDoesNotChangeJvmFacadeIdentity() throws {
        try withWorkspace { root in
            let artifact = root.appendingPathComponent("hello.jar")
            try assertJVMOutputInWorkspace(
                """
            @file:Suppress("UNUSED_VARIABLE")
            fun main() { println("default facade") }
            """,
                root: root,
                expected: "default facade\n",
                useJarLauncher: false
            )
            let archive = try ZipArchive(data: Data(contentsOf: artifact))
            #expect(archive.entries.contains { $0.name == "HelloKt.class" })
        }

        try withWorkspace { root in
            let result = try compile("""
            @file:JvmName("RenamedFacade")
            @file:Suppress("UNUSED_VARIABLE")
            fun renamedFacade() { println("renamed facade") }
            """, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent("hello.jar")
            let archive = try ZipArchive(data: Data(contentsOf: artifact))
            #expect(archive.entries.contains { $0.name == "RenamedFacade.class" })
            #expect(!archive.entries.contains { $0.name == "HelloKt.class" })
        }
    }
}
#endif
