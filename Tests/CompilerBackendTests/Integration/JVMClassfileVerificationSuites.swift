#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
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
    class Holder(val value: String)
    fun branchy(x: Int): Int {
        return if (x > 0) x else 0 - x
    }
    fun make(x: Int): Holder {
        if (x < 0) throw RuntimeException("negative")
        return Holder("1")
    }
    fun catching(x: Int): String {
        val retained = Holder("7")
        return try { Holder(make(x).value).value }
        catch (e: Exception) { "caught:" + retained.value }
    }
    fun main() { println(catching(branchy(1))); println(catching(-1)) }
    """

    @Test
    func readbackMatchesPlannedShape() throws {
        try withWorkspace { root in
            try compile(fixtureSource, root: root)
            let run = try java(["-cp", root.appendingPathComponent("classes").path, "HelloKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "1\ncaught:7\n")
            let verbose = try javap(["-v", "-cp", root.appendingPathComponent("classes").path, "HelloKt"])
            #expect(verbose.exitCode == 0, "\(verbose.stderr)")
            let readback = parseReadback(verbose.stdout)
            guard let branchy = readback.methods["branchy"], let catching = readback.methods["catching"], let main = readback.methods["main"] else {
                Issue.record("readback missing methods: \(readback.methods.keys.sorted())")
                return
            }
            // Descriptors read back exactly.
            #expect(branchy.descriptor == "(I)I")
            #expect(catching.descriptor == "(I)Ljava/lang/String;")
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

extension JVMBackendTests {
    @Test
    func importsModifiedUTF8StringConstants() throws {
        try withWorkspace { root in
            let source = #"""
            package dep;
            public class Text {
                public static final String ASCII = "constant";
                public static final String EMPTY = "";
                public static final String MIXED = "a\0é😀";
            }
            """#
            let input = root.appendingPathComponent("Text.java")
            let classes = root.appendingPathComponent("classes")
            try source.write(to: input, atomically: true, encoding: .utf8)
            let javacResult = try javac(["--release", "8", "-encoding", "UTF-8", "-d", classes.path, input.path])
            try #require(javacResult.exitCode == 0, "\(javacResult.stderr)")
            let index = try JVMClasspathIndex.load([classes.path])
            let info = try #require(index.classes["dep/Text"])
            let strings = info.fields.reduce(into: [String: String]()) { result, field in
                if case let .string(value)? = field.constantValue {
                    result[field.name] = value
                }
            }
            #expect(strings == ["ASCII": "constant", "EMPTY": "", "MIXED": "a\u{0}é😀"])

            let pool = JVMConstantPool()
            _ = try pool.utf8("a\u{0}é😀")
            var bytes = JVMBytes()
            pool.write(to: &bytes)
            let javaClass = try Data(contentsOf: classes.appendingPathComponent("dep/Text.class"))
            #expect(javaClass.range(of: Data(bytes.data.dropFirst(2))) != nil)
        }
    }

    @Test
    func modifiedUTF8MatchesLegacyWriterForEveryUTF16Unit() throws {
        #expect(try JVMModifiedUTF8.encode([]).isEmpty)
        for start in stride(from: 0, to: 0x1_0000, by: 0x4000) {
            let units = (start ..< start + 0x4000).map { UInt16($0) }
            // The previous Swift encoder provides a byte-for-byte oracle, including lone surrogates.
            var legacy: [UInt8] = []
            for unit in units {
                switch unit {
                case 1 ... 0x7F:
                    legacy.append(UInt8(unit))
                case 0 ... 0x7FF:
                    legacy.append(UInt8(0xC0 | (unit >> 6)))
                    legacy.append(UInt8(0x80 | (unit & 0x3F)))
                default:
                    legacy.append(UInt8(0xE0 | (unit >> 12)))
                    legacy.append(UInt8(0x80 | ((unit >> 6) & 0x3F)))
                    legacy.append(UInt8(0x80 | (unit & 0x3F)))
                }
            }
            let bytes = try JVMModifiedUTF8.encode(units)
            #expect(bytes == legacy)
            #expect(try legacy.withUnsafeBufferPointer(JVMModifiedUTF8.decode) == units)
        }
    }

    @Test
    func modifiedUTF8ConstantPoolEnforcesByteLength() throws {
        let value = String(repeating: "a", count: 65_529) + "😀"
        let pool = JVMConstantPool()
        _ = try pool.utf8(value)
        var bytes = JVMBytes()
        pool.write(to: &bytes)
        #expect(Array(bytes.data.prefix(5)) == [0, 2, 1, 0xFF, 0xFF])
        #expect(bytes.data.count == 5 + 65_535)
        #expect(Array(bytes.data.suffix(6)) == [0xED, 0xA0, 0xBD, 0xED, 0xB8, 0x80])
        #expect(throws: JVMEmissionError.self) {
            _ = try pool.utf8(value + "a")
        }
        #expect(throws: JVMEmissionError.self) {
            _ = try pool.utf8(String(repeating: "a", count: 65_536))
        }
    }

    @Test
    func modifiedUTF8PreservesLegacyReaderResultsAndOffsets() throws {
        // The old reader accepted overlong two- and three-byte encodings.
        let overlong: [UInt8] = [0xC1, 0x81, 0xE0, 0x80, 0x80]
        #expect(try overlong.withUnsafeBufferPointer(JVMModifiedUTF8.decode) == [0x41, 0])

        let cases: [(length: UInt8, bytes: [UInt8], consumed: Int)] = [
            (1, [], 0),                          // Truncated entry
            (2, [0x41, 0], 2),                   // Raw NUL after ASCII
            (1, [0x80], 1),                      // Continuation as a leading byte
            (4, [0xF0, 0x9F, 0x98, 0x80], 1),    // Four-byte UTF-8
            (1, [0xC2, 0x80], 1),                // Two-byte sequence crosses entry boundary
            (2, [0xC2, 0x41], 2),                // Invalid continuation
            (2, [0xE2, 0x82, 0xAC], 1),          // Three-byte sequence crosses entry boundary
            (3, [0xE2, 0x41, 0x80], 3),          // Invalid second byte
            (3, [0xE2, 0x82, 0x41], 3),          // Invalid third byte
        ]
        try withWorkspace { root in
            let file = root.appendingPathComponent("Broken.class")
            let header: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 52, 0, 2, 1, 0]
            for (length, bytes, consumed) in cases {
                let classFile = Data(header + [length] + bytes)
                try classFile.write(to: file)
                do {
                    _ = try JVMClasspathIndex.load([root.path])
                    Issue.record("Expected invalid modified UTF-8 to be rejected: \(bytes)")
                } catch let error as JVMFrontendError {
                    #expect(error.message == "Cannot read JVM class Broken.class at offset \(13 + consumed)/\(classFile.count): Invalid()")
                }
            }
        }
    }
}

extension JVMBackendTests {
    @Test
    func branchPatchRejectsShortTargetAtEndOfCode() {
        var assembler = branchFixture(wide: false, opcodePC: 0, targetPC: 3, codeSize: 3)
        do {
            _ = try assembler.finish()
            Issue.record("Expected a branch limit error for a target at the end of the code")
        } catch {
            #expect(String(describing: error) == "JVM inline default expression exceeds the branch limit.")
        }
    }

    @Test
    func branchPatchClassfileVerifiesAndRuns() throws {
        try withWorkspace { root in
            let result = try compile("""
            inline fun readDefault(n: Int = 2): Int = n
            fun main() {
                var i = 0
                var sum = 0
                while (i < 4) {
                    if (i != 2) sum += i
                    i++
                }
                println(sum + readDefault())
            }
            """, root: root, mode: .jvmClass)
            try #require(result.0 == 0, "\(result.1.map(\.message))")

            let classes = root.appendingPathComponent("classes").path
            let run = try java(["-cp", classes, "HelloKt"])
            #expect(run.exitCode == 0)
            #expect(run.stdout == "6\n")
            #expect(run.stderr.isEmpty)

            let disassembly = try javap(["-classpath", classes, "-c", "-p", "HelloKt"])
            try #require(disassembly.exitCode == 0)
            let branches = disassembly.stdout.split(separator: "\n").compactMap { line -> (Int, Substring, Int)? in
                let parts = line.split(whereSeparator: \.isWhitespace)
                guard parts.count == 3, parts[0].hasSuffix(":"),
                      let pc = Int(parts[0].dropLast()), let target = Int(parts[2]) else { return nil }
                return (pc, parts[1], target)
            }
            #expect(branches.contains { $0.1 == "goto_w" && $0.0 < $0.2 })
            #expect(branches.contains { $0.1 == "goto_w" && $0.0 > $0.2 })
            #expect(branches.contains { $0.1 == "ifeq" && $0.0 < $0.2 })
        }
    }

    private func branchFixture(wide: Bool, opcodePC: Int, targetPC: Int?, codeSize: Int) -> JVMAssembler {
        var assembler = JVMAssembler()
        assembler.code.data = Data(repeating: 0, count: opcodePC)
        if wide { assembler.jump(1) }
        else { assembler.shortBranch(0x99, to: 1) }
        assembler.code.data.count = codeSize
        assembler.labels[1] = targetPC
        return assembler
    }
}
#endif
