#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func throwableMembersDelegateToJDK() throws {
        let mode: EmitMode = .jvmClass
        let source = """
        fun main() {
            val exception = Exception("outer", Exception("inner"))
            println(exception.cause?.message)
            println(exception.stackTrace.size > 0)
            println(Exception("localized").localizedMessage)
            println(RuntimeException().localizedMessage)

            exception.addSuppressed(Exception("suppressed"))
            println(exception.suppressed.size)
            println(exception.suppressed[0].message)
            val suppressed = exception.getSuppressed()
            println(suppressed.size)
            println(suppressed[0].message)

            val initialized = Exception("initialized")
            println(initialized.initCause(Exception("init")) === initialized)
            println(initialized.cause?.message)

            try {
                throw Exception("printed")
            } catch (throwable: Exception) {
                throwable.printStackTrace()
            }
        }
        """
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")

            let application = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let execution = try java(["-cp", application.path, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "inner\ntrue\nlocalized\nnull\n1\nsuppressed\n1\nsuppressed\ntrue\ninit\n")
            let stderr = execution.stderr.replacingOccurrences(of: "\r\n", with: "\n")
            #expect(stderr.hasPrefix("java.lang.Exception: printed\n\tat "))

            let fixture = "throwableCoreMetadata.kt"
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib")
            let fixtureSource = try String(contentsOf: fixtures.appendingPathComponent(fixture), encoding: .utf8)
            let expected = try String(contentsOf: fixtures.appendingPathComponent("throwableCoreMetadata.out"), encoding: .utf8)
            try fixtureSource.write(to: root.appendingPathComponent(fixture), atomically: true, encoding: .utf8)
            let own = try ownStdlibLibrary().path
            let external = root.appendingPathComponent("throwable-core.jar").path
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", own, fixture, "-d", external], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let run = try java(["-Xverify:all", "-cp", external + ":" + own, "ThrowableCoreMetadataKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stderr.isEmpty)
            #expect(run.stdout == expected)
        }
    }

    @Test
    func localizedMessageUsesOverriddenJDKGetter() throws {
        try withWorkspace { root in
            let javaClasses = root.appendingPathComponent("java-classes", isDirectory: true)
            try FileManager.default.createDirectory(at: javaClasses, withIntermediateDirectories: true)
            let javaSource = root.appendingPathComponent("LocalizedException.java")
            try """
            package dep;
            public final class LocalizedException extends RuntimeException {
                public LocalizedException(String message) { super(message); }
                @Override public String getLocalizedMessage() { return "localized"; }
            }
            """.write(to: javaSource, atomically: true, encoding: .utf8)
            let javaCompilation = try javac(["--release", "8", "-d", javaClasses.path, javaSource.path])
            #expect(javaCompilation.exitCode == 0, "\(javaCompilation.stderr)")

            try assertJVMOutputInWorkspace(
                """
            import dep.LocalizedException
            fun Throwable.localizedLabel(): String? = localizedMessage
            fun main() {
                val exception = LocalizedException("ordinary")
                println(exception.message)
                println(exception.localizedMessage)
                println(exception.localizedLabel())
            }
            """,
                root: root,
                expected: "ordinary\nlocalized\nlocalized\n",
                mode: .jvmClass,
                classpath: [javaClasses.path],
                useJarLauncher: false
            )
        }
    }

    @Test
    func localizedMessageImplicitReceiverCompilesInDexWithoutClasspath() throws {
        try withWorkspace { root in
            let tools = root.appendingPathComponent("build-tools/36.1.0", isDirectory: true)
            let platform = root.appendingPathComponent("platforms/android-36.1", isDirectory: true)
            for directory in [tools, platform] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try writeFakeAndroidJar(to: platform.appendingPathComponent("android.jar"), root: root)
            let d8 = tools.appendingPathComponent("d8")
            try """
            #!/bin/sh
            set -eu
            output=
            program_jar=
            while [ "$#" -gt 0 ]; do
                case "$1" in *.jar) program_jar=$1 ;; esac
                if [ "$1" = --output ]; then output=$2; shift; fi
                shift
            done
            printf '%s\n' "$program_jar" > "$(dirname "$0")/program-input-path.txt"
            cp "$program_jar" "$(dirname "$0")/program-input.jar"
            dex_dir="${output}.contents"
            mkdir -p "$dex_dir"
            printf 'test dex' > "$dex_dir/classes.dex"
            (cd "$dex_dir" && zip -q "$output" classes.dex)
            rm -rf "$dex_dir"
            """.write(to: d8, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d8.path)

            let input = root.appendingPathComponent("Main.kt")
            try """
            fun Throwable.label(): String? = localizedMessage
            fun main() { println(Exception("x").label()) }
            """.write(to: input, atomically: true, encoding: .utf8)
            let output = root.appendingPathComponent("app.dex")
            let options = CompilerOptions(
                moduleName: "LocalizedMessageDex", inputs: [input.path], outputPath: output.path,
                emit: .dex, target: .hostDefault(), android: AndroidOptions(sdkPath: root.path)
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            #expect(result.exitCode == 0, "\(result.diagnostics.map(\.message))")
            #expect(FileManager.default.fileExists(atPath: output.path))
            let dex = try ZipArchive(data: Data(contentsOf: output))
            #expect(dex.entries.contains { $0.name == "classes.dex" })
            let originalProgramJar = try String(contentsOf: tools.appendingPathComponent("program-input-path.txt"), encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(originalProgramJar.hasSuffix("classes.jar"))
            let programJar = tools.appendingPathComponent("program-input.jar").path
            let programArchive = try ZipArchive(data: Data(contentsOf: URL(fileURLWithPath: programJar)))
            let programClasses = programArchive.entries.compactMap { entry -> String? in
                guard entry.name.hasSuffix(".class") else { return nil }
                return entry.name.dropLast(6).replacingOccurrences(of: "/", with: ".")
            }
            #expect(!programClasses.isEmpty)
            let bytecode = try javap(["-c", "-p", "-classpath", programJar] + programClasses)
            #expect(bytecode.exitCode == 0, "\(bytecode.stderr)")
            #expect(bytecode.stdout.contains("getLocalizedMessage:()Ljava/lang/String;"), "\(bytecode.stdout)")
        }
    }

}
#endif
