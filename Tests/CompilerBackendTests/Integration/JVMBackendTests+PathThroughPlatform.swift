#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func nioPathHelpersUseJavaFileSystem() throws {
        try withWorkspace { root in
            let file = root.appendingPathComponent("present.txt")
            let link = root.appendingPathComponent("link.txt")
            let absent = root.appendingPathComponent("absent.txt")
            let dangling = root.appendingPathComponent("dangling.txt")
            try "content".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
            try FileManager.default.createSymbolicLink(at: dangling, withDestinationURL: absent)
            try runM11("""
            import java.nio.file.LinkOption
            import java.nio.file.Path as NioPath
            import kotlin.io.path.Path
            import kotlin.io.path.absolute
            import kotlin.io.path.isRegularFile
            import kotlin.io.path.notExists

            fun main() {
                val file = Path("\(file.path)")
                val link = Path("\(link.path)")
                val dangling = Path("\(dangling.path)")
                val joined: NioPath = Path("\(root.path)", "present.txt")
                println(joined == file)
                println(Path("\(root.path)", *arrayOf("present.txt")) == file)
                println(file.absolute() == file)
                val relative = Path("present.txt")
                println(relative.absolute() != relative)
                val create: (String) -> NioPath = ::Path
                val absolute: (NioPath) -> NioPath = NioPath::absolute
                println(absolute(create("present.txt")) == relative.absolute())
                println(file.isRegularFile())
                println(link.isRegularFile())
                println(link.isRegularFile(LinkOption.NOFOLLOW_LINKS))
                val options = arrayOf(LinkOption.NOFOLLOW_LINKS)
                println(link.isRegularFile(*options))
                println(dangling.notExists())
                println(dangling.notExists(*options))
                println(Path("\(absent.path)").notExists())
            }
            """, expected: "true\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\nfalse\nfalse\ntrue\nfalse\ntrue\n", mode: .jvmJar, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedJavaExceptionIsAKotlinThrowable() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package api;
            public final class MissingActivity extends RuntimeException {
                public MissingActivity(String message) { super(message); }
            }
            """
            try provider.write(to: root.appendingPathComponent("MissingActivity.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-d", "dependency", "MissingActivity.java"], root: root)
            let classpath = [root.appendingPathComponent("dependency").path, stdlib.path]
            let source = """
            import api.MissingActivity

            fun main() {
                val base: Throwable = MissingActivity("missing")
                try {
                    throw base
                } catch (e: MissingActivity) {
                    println("caught")
                }
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "caught\n")

            let (_, rejected, errors) = try m22Build(
                root: root, sources: [("Bad.kt", "fun bad() { try {} catch (e: String) {} }")],
                name: "bad.jar", classpath: classpath
            )
            #expect(rejected != 0)
            #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0413" })
        }
    }
}
#endif
