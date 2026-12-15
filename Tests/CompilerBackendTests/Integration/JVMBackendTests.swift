#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct JVMBackendTests {
    func withWorkspace<T>(_ body: (URL) throws -> T) throws -> T {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("jvm-m1-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        return try body(root)
    }

    func compile(_ source: String, root: URL, mode: EmitMode, moduleName: String = "JVMTest", inputName: String = "hello.kt", flags: [String] = [], classpath: [String] = [], jvmTarget: JVMTarget = .java8, javaParameters: Bool = false, additionalSources: [(String, String)] = [], includeJVMRuntime: Bool = false, runtimeFlags: [String] = []) throws -> (Int, [Diagnostic]) {
        let input = root.appendingPathComponent(inputName)
        try source.write(to: input, atomically: true, encoding: .utf8)
        let extraInputs = try additionalSources.map { name, contents in
            let path = root.appendingPathComponent(name)
            try contents.write(to: path, atomically: true, encoding: .utf8)
            return path.path
        }
        let options = CompilerOptions(
            moduleName: moduleName, inputs: [input.path] + extraInputs,
            outputPath: root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path,
            emit: mode, target: .hostDefault(), frontendFlags: flags, runtimeFlags: runtimeFlags,
            jvmClasspath: classpath,
            jvmTarget: jvmTarget, javaParameters: javaParameters, includeJVMRuntime: includeJVMRuntime
        )
        // Default options deliberately request stdlib, to catch accidental
        // Native artifact preparation or source injection in the JVM route.
        #expect(!options.includeStdlib)
        let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
        return (result.exitCode, result.diagnostics)
    }

    func java(_ arguments: [String]) throws -> CommandResult {
        let executable = CommandRunner.resolveExecutable("java", fallback: "/usr/bin/java")
        let result = try CommandRunner.run(executable: executable, arguments: ["-Xverify:all", "-Dfile.encoding=UTF-8"] + arguments, timeout: 20)
        return result.withoutJavaLauncherNotes
    }

    func javac(_ arguments: [String]) throws -> CommandResult {
        let executable = CommandRunner.resolveExecutable("javac", fallback: "/usr/bin/javac")
        return try CommandRunner.run(executable: executable, arguments: arguments, timeout: 20)
    }

    func javap(_ arguments: [String]) throws -> CommandResult {
        let executable = CommandRunner.resolveExecutable("javap", fallback: "/usr/bin/javap")
        return try CommandRunner.run(executable: executable, arguments: arguments, timeout: 20)
    }

    func assertJVMOutput(
        _ source: String,
        expected: String,
        mode: EmitMode = .jvmJar,
        moduleName: String = "JVMTest",
        inputName: String = "hello.kt",
        flags: [String] = [],
        classpath: [String] = [],
        runtimeClasspath: [String]? = nil,
        jvmTarget: JVMTarget = .java8,
        javaParameters: Bool = false,
        additionalSources: [(String, String)] = [],
        includeJVMRuntime: Bool = false,
        runtimeFlags: [String] = [],
        mainClass: String = "HelloKt",
        useJarLauncher: Bool? = nil,
        javaOptions: [String] = [],
        programArguments: [String] = [],
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws {
        try withWorkspace { root in
            try assertJVMOutputInWorkspace(
                source,
                root: root,
                expected: expected,
                mode: mode,
                moduleName: moduleName,
                inputName: inputName,
                flags: flags,
                classpath: classpath,
                runtimeClasspath: runtimeClasspath,
                jvmTarget: jvmTarget,
                javaParameters: javaParameters,
                additionalSources: additionalSources,
                includeJVMRuntime: includeJVMRuntime,
                runtimeFlags: runtimeFlags,
                mainClass: mainClass,
                useJarLauncher: useJarLauncher,
                javaOptions: javaOptions,
                programArguments: programArguments,
                sourceLocation: sourceLocation
            )
        }
    }

    func assertJVMOutputInWorkspace(
        _ source: String,
        root: URL,
        expected: String,
        mode: EmitMode = .jvmJar,
        moduleName: String = "JVMTest",
        inputName: String = "hello.kt",
        flags: [String] = [],
        classpath: [String] = [],
        runtimeClasspath: [String]? = nil,
        jvmTarget: JVMTarget = .java8,
        javaParameters: Bool = false,
        additionalSources: [(String, String)] = [],
        includeJVMRuntime: Bool = false,
        runtimeFlags: [String] = [],
        mainClass: String = "HelloKt",
        useJarLauncher: Bool? = nil,
        javaOptions: [String] = [],
        programArguments: [String] = [],
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws {
        let compilation = try compile(
            source,
            root: root,
            mode: mode,
            moduleName: moduleName,
            inputName: inputName,
            flags: flags,
            classpath: classpath,
            jvmTarget: jvmTarget,
            javaParameters: javaParameters,
            additionalSources: additionalSources,
            includeJVMRuntime: includeJVMRuntime,
            runtimeFlags: runtimeFlags
        )
        try #require(compilation.0 == 0, "\(compilation.1.map(\.message))", sourceLocation: sourceLocation)

        let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
        let executionClasspath = classpath + (runtimeClasspath ?? [])
        let launchJar = useJarLauncher ?? (executionClasspath.isEmpty && mode == .jvmJar)
        let launchArguments = launchJar
            ? ["-jar", artifact]
            : ["-cp", ([artifact] + executionClasspath).joined(separator: ":"), mainClass]
        let arguments = javaOptions + launchArguments + programArguments
        let execution = try java(arguments)
        #expect(execution.exitCode == 0, "\(execution.stderr)", sourceLocation: sourceLocation)
        #expect(Array(execution.stdout.utf8) == Array(expected.utf8), sourceLocation: sourceLocation)
        #expect(execution.stderr.isEmpty, "\(execution.stderr)", sourceLocation: sourceLocation)
    }

    @discardableResult
    func assertJVMDiagnostics(
        _ source: String,
        expectedDiagnostics: [ExpectedDiagnostic]? = nil,
        code: String? = nil,
        messageContains: String? = nil,
        severity: DiagnosticSeverity? = nil,
        expectedExitCode: Int? = nil,
        forbidICE: Bool = false,
        preserveExistingOutput: Bool = false,
        outputShouldBeAbsent: Bool = false,
        mode: EmitMode = .jvmJar,
        moduleName: String = "JVMTest",
        inputName: String = "hello.kt",
        flags: [String] = [],
        classpath: [String] = [],
        jvmTarget: JVMTarget = .java8,
        javaParameters: Bool = false,
        additionalSources: [(String, String)] = [],
        includeJVMRuntime: Bool = false,
        runtimeFlags: [String] = [],
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> [Diagnostic] {
        return try withWorkspace { root in
            try assertJVMDiagnosticsInWorkspace(
                source,
                root: root,
                expectedDiagnostics: expectedDiagnostics,
                code: code,
                messageContains: messageContains,
                severity: severity,
                expectedExitCode: expectedExitCode,
                forbidICE: forbidICE,
                preserveExistingOutput: preserveExistingOutput,
                outputShouldBeAbsent: outputShouldBeAbsent,
                mode: mode,
                moduleName: moduleName,
                inputName: inputName,
                flags: flags,
                classpath: classpath,
                jvmTarget: jvmTarget,
                javaParameters: javaParameters,
                additionalSources: additionalSources,
                includeJVMRuntime: includeJVMRuntime,
                runtimeFlags: runtimeFlags,
                sourceLocation: sourceLocation
            )
        }
    }

    @discardableResult
    func assertJVMDiagnosticsInWorkspace(
        _ source: String,
        root: URL,
        expectedDiagnostics: [ExpectedDiagnostic]? = nil,
        code: String? = nil,
        messageContains: String? = nil,
        severity: DiagnosticSeverity? = nil,
        expectedExitCode: Int? = nil,
        forbidICE: Bool = false,
        preserveExistingOutput: Bool = false,
        outputShouldBeAbsent: Bool = false,
        mode: EmitMode = .jvmJar,
        moduleName: String = "JVMTest",
        inputName: String = "hello.kt",
        flags: [String] = [],
        classpath: [String] = [],
        jvmTarget: JVMTarget = .java8,
        javaParameters: Bool = false,
        additionalSources: [(String, String)] = [],
        includeJVMRuntime: Bool = false,
        runtimeFlags: [String] = [],
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> [Diagnostic] {
        let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
        let sentinel = Data("previous output".utf8)
        if preserveExistingOutput {
            try sentinel.write(to: output)
        }
        let result = try compile(
            source,
            root: root,
            mode: mode,
            moduleName: moduleName,
            inputName: inputName,
            flags: flags,
            classpath: classpath,
            jvmTarget: jvmTarget,
            javaParameters: javaParameters,
            additionalSources: additionalSources,
            includeJVMRuntime: includeJVMRuntime,
            runtimeFlags: runtimeFlags
        )
        if let expectedExitCode {
            #expect(result.0 == expectedExitCode, "\(result.1.map(\.message))", sourceLocation: sourceLocation)
        } else {
            #expect(result.0 != 0, "expected compilation to fail", sourceLocation: sourceLocation)
        }
        #expect(!result.1.isEmpty, "expected compilation failure diagnostics", sourceLocation: sourceLocation)
        if forbidICE {
            #expect(!result.1.contains { $0.code.hasPrefix("KSWIFTK-ICE") }, "\(result.1.map(\.message))", sourceLocation: sourceLocation)
        }
        if let expectedDiagnostics {
            assertExpectedDiagnostics(expectedDiagnostics, in: result.1, sourceLocation: sourceLocation)
        }
        if code != nil || messageContains != nil || severity != nil {
            #expect(result.1.contains {
                (code == nil || $0.code == code)
                    && (messageContains == nil || $0.message.contains(messageContains ?? ""))
                    && (severity == nil || $0.severity == severity)
            }, "\(result.1.map(\.message))", sourceLocation: sourceLocation)
        }
        if preserveExistingOutput {
            #expect(try Data(contentsOf: output) == sentinel, sourceLocation: sourceLocation)
        }
        if outputShouldBeAbsent {
            #expect(!FileManager.default.fileExists(atPath: output.path), sourceLocation: sourceLocation)
        }
        return result.1
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func helloWorldExecutesOnJVM(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("fun main() { println(\"Hello World\") }", root: root, mode: mode)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            let arguments = mode == .jvmJar
                ? ["-jar", root.appendingPathComponent("hello.jar").path]
                : ["-cp", root.appendingPathComponent("classes").path, "HelloKt"]
            let execution = try java(arguments)
            #expect(execution.stdout == "Hello World\n")
            #expect(execution.stderr.isEmpty)
            if mode == .jvmClass {
                let data = try Data(contentsOf: root.appendingPathComponent("classes/HelloKt.class"))
                #expect(Array(data.prefix(8)) == [0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 52])
            }
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func packageUnicodeEscapesAndPrintOrder(mode: EmitMode) throws {
        try withWorkspace { root in
            let source = #"""
            package demo.greeting
            fun main(): Unit {
                print("Hello, ")
                println("世界 😀\u0000\t\"\\")
                println()
                println("\uD83D\uDE00")
            }
            """#
            let result = try compile(source, root: root, mode: mode)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            let execution = try java(mode == .jvmJar
                ? ["-jar", root.appendingPathComponent("hello.jar").path]
                : ["-cp", root.appendingPathComponent("classes").path, "demo.greeting.HelloKt"])
            #expect(execution.stdout == "Hello, 世界 😀\0\t\"\\\n\n😀\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test(arguments: ["fun main() {}", "fun main() = println(\"expression\")"])
    func emptyAndExpressionBodies(source: String) throws {
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmJar)
            #expect(result.0 == 0)
            let execution = try java(["-jar", root.appendingPathComponent("hello.jar").path])
            #expect(execution.stdout == (source.contains("expression") ? "expression\n" : ""))
        }
    }

    @Test
    func wideConstantIndicesAndDeterministicArchive() throws {
        try withWorkspace { root in
            let source = "fun main() {\n" + (0..<300).map { "println(\"line\($0)\")" }.joined(separator: "\n") + "\n}"
            #expect(try compile(source, root: root, mode: .jvmJar).0 == 0)
            let output = root.appendingPathComponent("hello.jar")
            let first = try Data(contentsOf: output)
            #expect(try compile(source, root: root, mode: .jvmJar).0 == 0)
            #expect(try Data(contentsOf: output) == first)
            let execution = try java(["-jar", output.path])
            #expect(execution.stdout == (0..<300).map { "line\($0)\n" }.joined())
        }
    }

    @Test(arguments: [
        "fun main(args: Array<Int>) {}",
        "fun main(args: Array<String>?) {}",
        "fun main(args: Array<String?>) {}",
        "fun main(): Int = 1",
        "fun main() { unknown(\"wrong target\") }",
        "fun main() { print() }",
        "fun main() { println(missing = \"wrong argument\") }",
        "import other.println\nfun main() { println(\"wrong target\") }",
        "fun main() { @Missing println(\"ignored annotation\") }",
        "fun main() where T : Any { println(\"ignored constraint\") }",
        "fun main() { println(\"ignored trailing token\") garbage }",
        "fun main() = println(\"ignored trailing token\") garbage",
        "fun main() { label@ println(\"ignored label\") }",
    ])
    func rejectsUnsupportedProgramsWithoutWritingOutput(source: String) throws {
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmJar)
            #expect(result.0 == 1)
            #expect(result.1.contains { $0.severity == .error })
            #expect(!result.1.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("hello.jar").path))
        }
    }

    @Test(arguments: [65_536, 8_000])
    func rejectsClassfileLimitsWithoutReplacingExistingOutput(size: Int) throws {
        try withWorkspace { root in
            let output = root.appendingPathComponent("hello.jar")
            let original = Data("previous output".utf8)
            try original.write(to: output)
            let body = size == 65_536
                ? "println(\"" + String(repeating: "a", count: size) + "\")"
                : String(repeating: "println(\"a\")\n", count: size)
            let result = try compile("fun main() {\n\(body)\n}", root: root, mode: .jvmJar)
            #expect(result.0 == 1)
            #expect(result.1.contains { $0.code == "KSWIFTK-JVM-0002" })
            #expect(try Data(contentsOf: output) == original)
        }
    }

    @Test
    func rejectsIncrementalModeBeforeAccessingCache() throws {
        try withWorkspace { root in
            let result = try compile("fun main() {}", root: root, mode: .jvmJar, flags: ["incremental"])
            #expect(result.0 == 1)
            #expect(result.1.contains { $0.severity == .error })
        }
    }

    @Test(arguments: [JVMTarget.java16, .java21])
    func jvmRecordEmitsRecordClassfileAndJavaConsumerCanReflectIt(target: JVMTarget) throws {
        try withWorkspace { root in
            let source = "import kotlin.jvm.JvmRecord\n@JvmRecord data class Point(val x: Int, val y: Int)"
            let annotation = ("JvmRecord.kt", "package kotlin.jvm\nannotation class JvmRecord")
            let result = try compile(source, root: root, mode: .jvmClass, jvmTarget: target, additionalSources: [annotation])
            #expect(result.0 == 0, "\(result.1.map(\.message))")

            let classes = root.appendingPathComponent("classes")
            let classData = try Data(contentsOf: classes.appendingPathComponent("Point.class"))
            let majorVersion = target.classFileMajorVersion
            #expect(Array(classData.prefix(8)) == [
                0xCA, 0xFE, 0xBA, 0xBE, 0, 0,
                UInt8(truncatingIfNeeded: majorVersion >> 8),
                UInt8(truncatingIfNeeded: majorVersion)
            ])

            let inspection = try javap(["-v", "-p", "-classpath", classes.path, "Point"])
            #expect(inspection.exitCode == 0, "\(inspection.stderr)")
            #expect(inspection.stdout.contains("major version: \(majorVersion)"))
            #expect(inspection.stdout.contains("public final class Point extends java.lang.Record"))
            #expect(inspection.stdout.contains("public final int x();"))
            #expect(inspection.stdout.contains("public final int y();"))
            #expect(inspection.stdout.contains("Ljava/lang/Record;"))
            #expect(!inspection.stdout.contains("getX"))
            #expect(inspection.stdout.contains("Record:\n  int x;\n    descriptor: I"))
            #expect(inspection.stdout.contains("\n  int y;\n    descriptor: I"))

            let consumer = root.appendingPathComponent("RecordConsumer.java")
            let consumerClasses = root.appendingPathComponent("consumer")
            try FileManager.default.createDirectory(at: consumerClasses, withIntermediateDirectories: true)
            try """
            import java.util.Arrays;
            import java.util.stream.Collectors;

            public class RecordConsumer {
                public static void main(String[] args) {
                    if (!Point.class.isRecord()) throw new AssertionError("Point is not a record");
                    String names = Arrays.stream(Point.class.getRecordComponents())
                        .map(component -> component.getName() + ":" + component.getType().getSimpleName())
                        .collect(Collectors.joining(","));
                    if (!names.equals("x:int,y:int")) throw new AssertionError(names);
                    Point point = new Point(3, 5);
                    if (point.x() != 3 || point.y() != 5) throw new AssertionError("component accessors");
                    System.out.println(names + "=" + point.x() + "," + point.y());
                }
            }
            """.write(to: consumer, atomically: true, encoding: .utf8)
            let compilation = try javac(["-cp", classes.path, "-d", consumerClasses.path, consumer.path])
            #expect(compilation.exitCode == 0, "\(compilation.stderr)")
            let execution = try java(["-cp", classes.path + ":" + consumerClasses.path, "RecordConsumer"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "x:int,y:int=3,5\n")
        }
    }

    @Test(arguments: [JVMTarget.java8, .java15])
    func jvmRecordRejectsTargetsBeforeJava16(target: JVMTarget) throws {
        try withWorkspace { root in
            let source = "import kotlin.jvm.JvmRecord\n@JvmRecord data class Point(val x: Int)"
            let annotation = ("JvmRecord.kt", "package kotlin.jvm\nannotation class JvmRecord")
            let result = try compile(source, root: root, mode: .jvmClass, jvmTarget: target, additionalSources: [annotation])
            #expect(result.0 == 1)
            #expect(result.1.contains { $0.code == "KSWIFTK-SEMA-JVM-RECORD" && $0.message.contains("target 16 or later") })
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("classes/Point.class").path))
        }
    }

    @Test
    func ordinaryDataClassKeepsJava8GetterAbi() throws {
        try withWorkspace { root in
            let result = try compile("data class Point(val x: Int)", root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            let inspection = try javap(["-v", "-p", "-classpath", root.appendingPathComponent("classes").path, "Point"])
            #expect(inspection.exitCode == 0, "\(inspection.stderr)")
            #expect(inspection.stdout.contains("major version: 52"))
            #expect(inspection.stdout.contains("public final class Point extends java.lang.Object"))
            #expect(inspection.stdout.contains("public final int getX();"))
            #expect(!inspection.stdout.contains("Record:\n"))
        }
    }
}
#endif
