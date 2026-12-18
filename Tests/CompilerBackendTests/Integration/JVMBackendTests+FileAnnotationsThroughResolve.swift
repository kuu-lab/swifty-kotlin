#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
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

extension JVMBackendTests {
    @Test
    func fileExtensionLinksAgainstOwnStdlibAndUsesTheFileName() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let source = """
            import java.io.File
            fun main() {
                println(File("name").extension)
                println(File("dir.txt/name").extension)
                println(File("settings.preferences_pb").extension)
                println(File("archive.tar.gz").extension)
                println(File("name.").extension)
                println(File(".profile").extension)
            }
            """
            try source.write(to: root.appendingPathComponent("FileExtensionProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["FileExtensionProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-Xverify:all", "-cp", app.path + ":" + official, "FileExtensionProbeKt"])
            let precompiled = try java(["-Xverify:all", "-cp", app.path + ":" + own.path, "FileExtensionProbeKt"])
            #expect(precompiled.stdout == reference.stdout)

            try assertJVMOutputInWorkspace(source, root: root, expected: reference.stdout, moduleName: "M22", inputName: "FileExtensionProbe.kt", classpath: [own.path], mainClass: "FileExtensionProbeKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}

extension JVMBackendTests {
    @Test
    func fileResolveMatchesKotlincAndOwnStdlib() throws {
        let source = """
        import java.io.File

        fun main() {
            println(File("parent").resolve("child").getPath())
            println(File("parent/").resolve("child").getPath())
            println(File("/tmp/parent").resolve("/abs").getPath())
            println(File("parent").resolve("").getPath())
            println(File("parent").resolve("../child").getPath())
            println(File("parent").resolve(File("child")).getPath())
        }
        """
        try withWorkspace { root in
            try runRuntimeParity(
                source,
                expected: "parent/child\nparent/child\n/abs\nparent\nparent/../child\nparent/child\n",
                mode: .jvmJar,
                root: root
            )
        }
    }
}
#endif
