#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

/// KUU-4891: readback infrastructure for emitted classfiles. javap output is
/// parsed back into structured values — descriptor, max_stack / max_locals,
/// exception table rows, StackMapTable frames — so the plan can be compared
/// against the bytes meaningfully, and JVM verification errors are recorded
/// distinctly from user-code exceptions.
@Suite
struct JVMClassFileReadbackTests {
    struct MethodReadback {
        var descriptor: String = ""
        var maxStack: Int = -1
        var maxLocals: Int = -1
        var exceptionTableRows: Int = 0
        var stackMapEntries: Int = 0
    }

    struct ClassReadback {
        var methods: [String: MethodReadback] = [:]
    }

    enum ExecutionFailure: Equatable {
        case verificationError
        case userException(String)
        case other
    }

    func withWorkspace(_ body: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("jvm-readback-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root)
    }

    func compile(_ source: String, root: URL) throws {
        let input = root.appendingPathComponent("hello.kt")
        try source.write(to: input, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "JVMTest", inputs: [input.path],
            outputPath: root.appendingPathComponent("classes").path,
            emit: .jvmClass, target: .hostDefault(), frontendFlags: [], runtimeFlags: [],
            jvmClasspath: [], jvmTarget: .java8, javaParameters: false, includeJVMRuntime: false
        )
        let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
        #expect(result.exitCode == 0, "\(result.diagnostics.map(\.message))")
    }

    func java(_ arguments: [String]) throws -> CommandResult {
        let executable = CommandRunner.resolveExecutable("java", fallback: "/usr/bin/java")
        do {
            let result = try CommandRunner.run(executable: executable, arguments: JVMTestLaunchOptions.arguments(executable: executable, arguments: ["-Xverify:all", "-Dfile.encoding=UTF-8"] + arguments), timeout: 20)
            return result.withoutJavaLauncherNotes
        } catch CommandRunnerError.nonZeroExit(let failed) {
            // Failed executions carry the meaningful evidence (verification
            // errors and user exceptions), so they are returned, not thrown.
            return failed.withoutJavaLauncherNotes
        }
    }

    func javap(_ arguments: [String]) throws -> CommandResult {
        let executable = CommandRunner.resolveExecutable("javap", fallback: "/usr/bin/javap")
        do {
            return try CommandRunner.run(executable: executable, arguments: arguments, timeout: 20)
        } catch CommandRunnerError.nonZeroExit(let failed) {
            return failed
        }
    }

    /// Parses `javap -v` output into per-method readback values. This is the
    /// meaningful comparison surface: descriptors are exact strings, stack /
    /// locals are the verifier-visible limits, and exception table rows and
    /// stack map frames are counted rather than byte-compared.
    func parseReadback(_ javapOutput: String) -> ClassReadback {
        var result = ClassReadback()
        var pendingName: String?
        var current: String?
        var inExceptionTable = false
        for line in javapOutput.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // Method declaration lines end in `();` or `);` and contain a name.
            if line.hasPrefix("  "), !line.hasPrefix("    "),
               trimmed.hasSuffix(";"), trimmed.contains("("),
               !trimmed.hasPrefix("descriptor:"), !trimmed.hasPrefix("flags:") {
                if let open = trimmed.lastIndex(of: "(") {
                    var name = String(trimmed[..<open]).split(separator: " ").last.map(String.init) ?? ""
                    if name.hasPrefix("class ") || name.isEmpty { name = "" }
                    if !name.isEmpty { pendingName = name }
                }
                inExceptionTable = false
                continue
            }
            if trimmed.hasPrefix("descriptor:"), let name = pendingName {
                let descriptor = trimmed.replacingOccurrences(of: "descriptor:", with: "").trimmingCharacters(in: .whitespaces)
                result.methods[name] = MethodReadback(descriptor: descriptor)
                current = name
                pendingName = nil
                inExceptionTable = false
                continue
            }
            guard let name = current else { continue }
            if trimmed.hasPrefix("stack=") {
                // `stack=2, locals=3, args_size=1`
                let fields = trimmed.split(separator: ",")
                if let stackField = fields.first, let eq = stackField.firstIndex(of: "=") {
                    result.methods[name]?.maxStack = Int(stackField[stackField.index(after: eq)...].trimmingCharacters(in: .whitespaces)) ?? -1
                }
                if fields.count > 1, let eq = fields[1].firstIndex(of: "=") {
                    result.methods[name]?.maxLocals = Int(fields[1][fields[1].index(after: eq)...].trimmingCharacters(in: .whitespaces)) ?? -1
                }
                inExceptionTable = false
                continue
            }
            if trimmed.hasPrefix("Exception table:") {
                inExceptionTable = true
                continue
            }
            if inExceptionTable {
                // The `from to target type` header line stays inside the table;
                // only a genuinely non-row line ends it.
                if trimmed.hasPrefix("from") { continue }
                let columns = trimmed.split(separator: " ", omittingEmptySubsequences: true)
                if columns.count >= 4, Int(columns[0]) != nil, Int(columns[1]) != nil {
                    result.methods[name]?.exceptionTableRows += 1
                    continue
                }
                inExceptionTable = false
            }
            if trimmed.hasPrefix("StackMapTable: number_of_entries = ") {
                let value = trimmed.replacingOccurrences(of: "StackMapTable: number_of_entries = ", with: "")
                result.methods[name]?.stackMapEntries = Int(value) ?? 0
                inExceptionTable = false
                continue
            }
        }
        return result
    }

    /// Distinguishes verification errors from user-code exceptions in a failed
    /// JVM execution — the recording contract of the readback harness.
    func classifyFailure(_ execution: CommandResult) -> ExecutionFailure {
        if execution.stderr.contains("java.lang.VerifyError") || execution.stderr.contains("VerifyError") {
            return .verificationError
        }
        if let exceptionLine = execution.stderr.split(separator: "\n").first(where: { $0.contains("Exception") }),
           let exceptionName = exceptionLine.split(separator: ":").first {
            return .userException(String(exceptionName).trimmingCharacters(in: .whitespaces))
        }
        return .other
    }

    let fixtureSource = """
    fun branchy(x: Int): Int {
        return if (x > 0) x else 0 - x
    }
    fun catching(): String {
        return try { branchy(1).toString() } catch (e: Exception) { "caught" }
    """
    + "}\nfun main() { println(catching()) }\n"

    @Test
    func readbackMatchesPlannedShape() throws {
        try withWorkspace { root in
            try compile(fixtureSource, root: root)
            let run = try java(["-cp", root.appendingPathComponent("classes").path, "HelloKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "1\n")
            let verbose = try javap(["-v", "-cp", root.appendingPathComponent("classes").path, "HelloKt"])
            #expect(verbose.exitCode == 0, "\(verbose.stderr)")
            let readback = parseReadback(verbose.stdout)
            guard let branchy = readback.methods["branchy"], let catching = readback.methods["catching"], let main = readback.methods["main"] else {
                Issue.record("readback missing methods: \(readback.methods.keys.sorted())")
                return
            }
            // Descriptors read back exactly.
            #expect(branchy.descriptor == "(I)I")
            #expect(catching.descriptor == "()Ljava/lang/String;")
            #expect(main.descriptor == "([Ljava/lang/String;)V")
            // Verifier-visible limits are meaningful positive values.
            #expect(branchy.maxStack > 0)
            #expect(branchy.maxLocals >= 1)
            #expect(catching.maxStack > 0)
            #expect(catching.maxLocals >= 0)
            // The try/catch produces exactly one exception table row.
            #expect(catching.exceptionTableRows == 1)
            // Branching code carries stack map frames for the verifier.
            #expect(branchy.stackMapEntries + catching.stackMapEntries >= 1)
        }
    }

    @Test
    func differenceFixtureReflectsInReadback() throws {
        try withWorkspace { root in
            let base = "fun pick(x: Int): Int { return if (x > 0) 1 else 2 }\nfun main() { println(pick(1)) }\n"
            let extraBranch = "fun pick(x: Int): Int { return if (x > 0) { if (x > 5) 3 else 1 } else 2 }\nfun main() { println(pick(1)) }\n"
            func readbackEntries(_ source: String, in directory: URL) throws -> Int {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try compile(source, root: directory)
                let verbose = try javap(["-v", "-cp", directory.appendingPathComponent("classes").path, "HelloKt"])
                let readback = parseReadback(verbose.stdout)
                return readback.methods["pick"]?.stackMapEntries ?? -1
            }
            let baseEntries = try readbackEntries(base, in: root.appendingPathComponent("base"))
            let variantEntries = try readbackEntries(extraBranch, in: root.appendingPathComponent("variant"))
            // The added branch is visible in the readback: the variant's merge
            // points grow the frame count beyond the base fixture's.
            #expect(baseEntries >= 1)
            #expect(variantEntries > baseEntries)
        }
    }

    @Test
    func verifierErrorDistinguishedFromUserException() throws {
        try withWorkspace { root in
            // User-code exception: execution fails with the exception, and it
            // must NOT be recorded as a verification failure.
            let throwing = "fun main() { throw RuntimeException(\"boom-user\") }\n"
            try compile(throwing, root: root)
            let userRun = try java(["-cp", root.appendingPathComponent("classes").path, "HelloKt"])
            #expect(userRun.exitCode != 0)
            #expect(userRun.stderr.contains("RuntimeException"), "\(userRun.stderr)")
            if case .userException = classifyFailure(userRun) {} else {
                Issue.record("user exception misclassified: \(userRun.stderr)")
            }

            // Verification error: corrupting one opcode inside the emitted
            // code makes the JVM verifier reject the class. The failure must
            // be recorded as a verification error, not a user exception.
            let valid = "fun main() { println(\"ok-verify\") }\n"
            let corruptRoot = root.appendingPathComponent("corrupt")
            try FileManager.default.createDirectory(at: corruptRoot, withIntermediateDirectories: true)
            try compile(valid, root: corruptRoot)
            let classURL = corruptRoot.appendingPathComponent("classes/HelloKt.class")
            var bytes = [UInt8](try Data(contentsOf: classURL))
            // Patch the last invokestatic/invokevirtual opcode (0xB8/0xB6) —
            // inside the small fixture's code, near the end of the class — to
            // the reserved opcode 0xFF.
            var patched = false
            for index in stride(from: bytes.count - 1, through: 0, by: -1) where bytes[index] == 0xB8 || bytes[index] == 0xB6 {
                bytes[index] = 0xFF
                patched = true
                break
            }
            #expect(patched)
            try Data(bytes).write(to: classURL)
            let corruptRun = try java(["-cp", corruptRoot.appendingPathComponent("classes").path, "HelloKt"])
            #expect(corruptRun.exitCode != 0)
            #expect(classifyFailure(corruptRun) == .verificationError, "\(corruptRun.stderr)")

        }
    }

    @Test
    func valueClassMethodHashMatchesKotlincClassfile() throws {
        try withWorkspace { root in
            let source = """
            @JvmInline value class Token(val value: String)
            class Holder {
                fun read(token: Token): String = token.value
                fun token(): Token = Token("x")
            }
            """
            try compile(source, root: root)
            let candidate = try javap(["-p", "-cp", root.appendingPathComponent("classes").path, "Holder"])
            #expect(candidate.exitCode == 0, "\(candidate.stderr)")
            let candidateNames = declaredMethodNames(candidate.stdout)
            #expect(candidateNames.contains("read-4JFcA1M"), "\(candidate.stdout)")
            #expect(candidateNames.contains("token-BtjUYRY"), "\(candidate.stdout)")

            let referenceRoot = root.appendingPathComponent("reference")
            try FileManager.default.createDirectory(at: referenceRoot, withIntermediateDirectories: true)
            try source.write(to: referenceRoot.appendingPathComponent("Token.kt"), atomically: true, encoding: .utf8)
            let kotlinc = try CommandRunner.run(
                executable: CommandRunner.resolveExecutable("kotlinc", fallback: "/usr/bin/kotlinc"),
                arguments: ["Token.kt", "-d", "classes"],
                currentDirectoryPath: referenceRoot.path,
                timeout: 60
            )
            try #require(kotlinc.exitCode == 0, "\(kotlinc.stderr)")
            let reference = try javap(["-p", "-cp", referenceRoot.appendingPathComponent("classes").path, "Holder"])
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let referenceNames = declaredMethodNames(reference.stdout)
            func hashedNames(_ names: [String]) -> Set<String> {
                Set(names.filter { name in
                    guard let suffix = name.split(separator: "-").last else { return false }
                    return suffix.count == 7 && suffix.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
                })
            }
            let candidateHashes = hashedNames(candidateNames)
            let referenceHashes = hashedNames(referenceNames)
            #expect(!referenceHashes.isEmpty, "\(reference.stdout)")
            #expect(candidateHashes == referenceHashes, "candidate: \(candidateHashes), reference: \(referenceHashes)")
        }
    }

    private func declaredMethodNames(_ javapOutput: String) -> [String] {
        javapOutput.split(separator: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("  "), !line.hasPrefix("    "), trimmed.hasSuffix(";"), trimmed.contains("("),
                  !trimmed.hasPrefix("descriptor:"), !trimmed.hasPrefix("flags:") else { return nil }
            guard let open = trimmed.lastIndex(of: "(") else { return nil }
            return trimmed[..<open].split(separator: " ").last.map(String.init)
        }
    }

}
#endif
