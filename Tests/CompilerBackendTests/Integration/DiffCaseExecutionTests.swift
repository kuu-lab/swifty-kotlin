#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

enum DiffCaseExecutionSurface: String, Sendable {
    case source
    case artifact
}

enum DiffCaseArtifactKind: String, Sendable {
    case shared
    case fresh
}

struct DiffCaseExecutionConfiguration: Sendable {
    let surface: DiffCaseExecutionSurface
    let optimization: Int
}

struct DiffCaseExecutionSpec: Sendable {
    let casePath: String
    let moduleName: String
    let configurations: [DiffCaseExecutionConfiguration]
    let artifactKind: DiffCaseArtifactKind
    let expectedOutput: String
    let expectsEmptyStderr: Bool
    let runTimeout: TimeInterval
}

struct DiffCaseExecutionInvocation: Sendable, CustomTestStringConvertible {
    let spec: DiffCaseExecutionSpec
    let surface: DiffCaseExecutionSurface
    let optimization: Int

    var testDescription: String {
        "\(spec.casePath)/\(surface.rawValue)/O\(optimization)"
    }
}

enum DiffCaseExecutionManifest {
    private static let directive = "KSWIFTK_EXECUTION_TEST:"

    static let invocations: [DiffCaseExecutionInvocation] = discoverInvocations()
    static let shardCount = 8

    static let artifactInvocations: [DiffCaseExecutionInvocation] = invocations.filter(usesArtifact)

    static func invocations(shard: Int) -> [DiffCaseExecutionInvocation] {
        precondition((0..<shardCount).contains(shard), "Invalid DiffCaseExecutionTests shard \(shard)")
        let shardedInvocations = invocations.filter { !usesArtifact($0) }
        let grouped = Dictionary(grouping: shardedInvocations, by: { $0.spec.casePath })
        let weightedCases = grouped.keys.map { casePath in
            (casePath: casePath, weight: grouped[casePath]?.count ?? 0)
        }.sorted { left, right in
            if left.weight != right.weight { return left.weight > right.weight }
            return left.casePath < right.casePath
        }

        var assignments = [[String]](repeating: [], count: shardCount)
        var loads = [Int](repeating: 0, count: shardCount)
        for weightedCase in weightedCases {
            let target = loads.indices.min { left, right in
                if loads[left] != loads[right] { return loads[left] < loads[right] }
                return left < right
            }!
            assignments[target].append(weightedCase.casePath)
            loads[target] += weightedCase.weight
        }

        return assignments[shard].sorted().flatMap { casePath in
            grouped[casePath] ?? []
        }
    }

    private static func repositoryRoot() -> URL {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: root.appendingPathComponent("Package.swift").path) {
            let parent = root.deletingLastPathComponent()
            precondition(parent != root, "Package.swift not found above \(#filePath)")
            root = parent
        }
        return root
    }

    private static func discoverInvocations() -> [DiffCaseExecutionInvocation] {
        let root = repositoryRoot()
        let casesRoot = root.appendingPathComponent("Scripts/diff_cases")
        guard let enumerator = FileManager.default.enumerator(
            at: casesRoot,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            preconditionFailure("Could not enumerate \(casesRoot.path)")
        }

        let caseSelection = environmentList("KSWIFTK_EXECUTION_TEST_CASES")
        let surfaceSelection = environmentList("KSWIFTK_EXECUTION_TEST_SURFACES")
        let optimizationSelection = environmentList("KSWIFTK_EXECUTION_TEST_OPTIMIZATIONS")

        var specs: [DiffCaseExecutionSpec] = []
        for object in enumerator {
            guard let url = object as? URL, url.pathExtension == "kt" else { continue }
            guard let source = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let directiveLines = source.split(separator: "\n", omittingEmptySubsequences: false).compactMap { line -> String? in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("//") else { return nil }
                let comment = trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces)
                guard comment.hasPrefix(directive) else { return nil }
                return String(comment.dropFirst(directive.count)).trimmingCharacters(in: .whitespaces)
            }
            precondition(directiveLines.count <= 1, "\(url.path) has multiple \(directive) directives")
            guard let directiveLine = directiveLines.first else { continue }
            let spec = parseSpec(directiveLine, source: source, caseURL: url, casesRoot: casesRoot)
            if caseSelection.isEmpty || caseSelection.contains(where: { spec.casePath.contains($0) }) {
                specs.append(spec)
            }
        }

        return specs.sorted { $0.casePath < $1.casePath }.flatMap { spec in
            spec.configurations.map { configuration in
                DiffCaseExecutionInvocation(
                    spec: spec,
                    surface: configuration.surface,
                    optimization: configuration.optimization
                )
            }
        }.filter { invocation in
            (surfaceSelection.isEmpty || surfaceSelection.contains(invocation.surface.rawValue))
                && (optimizationSelection.isEmpty || optimizationSelection.contains("O\(invocation.optimization)"))
        }
    }

    private static func usesArtifact(_ invocation: DiffCaseExecutionInvocation) -> Bool {
        invocation.surface == .artifact
    }

    private static func environmentList(_ key: String) -> [String] {
        ProcessInfo.processInfo.environment[key]?.split(separator: ",").map(String.init) ?? []
    }

    private static func parseSpec(
        _ directiveLine: String,
        source: String,
        caseURL: URL,
        casesRoot: URL
    ) -> DiffCaseExecutionSpec {
        var options: [String: String] = [:]
        for field in directiveLine.split(whereSeparator: { $0.isWhitespace }) {
            let parts = field.split(separator: "=", maxSplits: 1)
            precondition(parts.count == 2, "Invalid KSWIFTK_EXECUTION_TEST field '\(field)' in \(caseURL.path)")
            precondition(options[String(parts[0])] == nil, "Duplicate KSWIFTK_EXECUTION_TEST key '\(parts[0])' in \(caseURL.path)")
            options[String(parts[0])] = String(parts[1])
        }

        let moduleName = options["module"] ?? defaultModuleName(for: caseURL)
        let configurations: [DiffCaseExecutionConfiguration]
        if let rawConfigurations = options["configs"] {
            precondition(
                options["surfaces"] == nil && options["opt"] == nil,
                "configs cannot be combined with surfaces or opt in \(caseURL.path)"
            )
            configurations = parseList(rawConfigurations, default: []).map { value in
                parseConfiguration(value, caseURL: caseURL)
            }
        } else {
            let surfaces = parseList(options["surfaces"], default: ["source", "artifact"]).map { value -> DiffCaseExecutionSurface in
                guard let surface = DiffCaseExecutionSurface(rawValue: value) else {
                    preconditionFailure("Invalid surface '\(value)' in \(caseURL.path)")
                }
                return surface
            }
            let optimizations = parseList(options["opt"], default: ["O0", "O2"]).map { value -> Int in
                parseOptimization(value, caseURL: caseURL)
            }
            configurations = surfaces.flatMap { surface in
                optimizations.map { optimization in
                    DiffCaseExecutionConfiguration(surface: surface, optimization: optimization)
                }
            }
        }
        let timeout = options["timeout"].map { value -> TimeInterval in
            guard let timeout = TimeInterval(value), timeout > 0 else {
                preconditionFailure("Invalid timeout '\(value)' in \(caseURL.path)")
            }
            return timeout
        } ?? 10
        let artifactKind = options["artifact"].map { value -> DiffCaseArtifactKind in
            guard let kind = DiffCaseArtifactKind(rawValue: value) else {
                preconditionFailure("Invalid artifact kind '\(value)' in \(caseURL.path)")
            }
            return kind
        } ?? .shared
        let expectsEmptyStderr = options["stderr"] != "any"
        let expectedOutput = expectedOutput(options["expected"], source: source, caseURL: caseURL)
        let relativePath = caseURL.path.replacingOccurrences(of: casesRoot.path + "/", with: "")

        let allowedKeys: Set<String> = ["module", "surfaces", "opt", "configs", "timeout", "stderr", "expected", "artifact"]
        for key in options.keys where !allowedKeys.contains(key) {
            preconditionFailure("Unknown KSWIFTK_EXECUTION_TEST key '\(key)' in \(caseURL.path)")
        }

        return DiffCaseExecutionSpec(
            casePath: relativePath,
            moduleName: moduleName,
            configurations: configurations,
            artifactKind: artifactKind,
            expectedOutput: expectedOutput,
            expectsEmptyStderr: expectsEmptyStderr,
            runTimeout: timeout
        )
    }

    private static func parseList(_ rawValue: String?, default defaultValue: [String]) -> [String] {
        guard let rawValue else { return defaultValue }
        let values = rawValue.split(separator: ",").map { String($0) }
        precondition(!values.isEmpty, "Empty list in KSWIFTK_EXECUTION_TEST")
        return values
    }

    private static func parseConfiguration(_ value: String, caseURL: URL) -> DiffCaseExecutionConfiguration {
        let parts = value.split(separator: ":", maxSplits: 1)
        precondition(parts.count == 2, "Invalid configuration '\(value)' in \(caseURL.path)")
        guard let surface = DiffCaseExecutionSurface(rawValue: String(parts[0])) else {
            preconditionFailure("Invalid surface '\(parts[0])' in \(caseURL.path)")
        }
        return DiffCaseExecutionConfiguration(
            surface: surface,
            optimization: parseOptimization(String(parts[1]), caseURL: caseURL)
        )
    }

    private static func parseOptimization(_ value: String, caseURL: URL) -> Int {
        precondition(value.hasPrefix("O"), "Invalid optimization '\(value)' in \(caseURL.path)")
        guard let level = Int(value.dropFirst()), OptimizationLevel(rawValue: level) != nil else {
            preconditionFailure("Invalid optimization '\(value)' in \(caseURL.path)")
        }
        return level
    }

    private static func defaultModuleName(for caseURL: URL) -> String {
        let basename = caseURL.deletingPathExtension().lastPathComponent
        let parts = basename.split { !$0.isLetter && !$0.isNumber }
        let name = parts.map { part in
            part.prefix(1).uppercased() + part.dropFirst()
        }.joined()
        return name.isEmpty ? "DiffCaseExecution" : name
    }

    private static func expectedOutput(_ rawPath: String?, source: String, caseURL: URL) -> String {
        if let rawPath {
            let baseDirectory = caseURL.deletingLastPathComponent()
            let expectedURL = baseDirectory.appendingPathComponent(rawPath).standardizedFileURL
            precondition(
                expectedURL.path.hasPrefix(baseDirectory.standardizedFileURL.path + "/"),
                "Expected output path escapes the case directory in \(caseURL.path)"
            )
            guard let expected = try? String(contentsOf: expectedURL, encoding: .utf8) else {
                preconditionFailure("Expected output not found: \(expectedURL.path)")
            }
            return expected
        }

        let baseURL = caseURL.deletingPathExtension()
        for suffix in ["swift-test.expected", "expected"] {
            let defaultURL = baseURL.appendingPathExtension(suffix)
            if let expected = try? String(contentsOf: defaultURL, encoding: .utf8) {
                return expected
            }
        }

        var lines: [String] = []
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("//") else { continue }
            let comment = trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces)
            for prefix in ["EXPECT-STDOUT:", "DIFF_EXPECT_STDOUT:"] {
                if comment.hasPrefix(prefix) {
                    var value = String(comment.dropFirst(prefix.count))
                    if value.hasPrefix(" ") { value.removeFirst() }
                    lines.append(value)
                }
            }
        }
        precondition(!lines.isEmpty, "\(caseURL.path) needs a .expected sidecar or EXPECT-STDOUT lines")
        return lines.map { $0 + "\n" }.joined()
    }
}

enum DiffCaseExecutionRunner {
    static func run(invocation: DiffCaseExecutionInvocation) throws {
        let spec = invocation.spec
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let sourceURL = repository.appendingPathComponent("Scripts/diff_cases/\(spec.casePath)")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let input = directory.appendingPathComponent(sourceURL.lastPathComponent)
        try FileManager.default.copyItem(at: sourceURL, to: input)
        let originalInput = try Data(contentsOf: input)
        let output = directory.appendingPathComponent("program").path
        let artifactPath: String?
        if invocation.surface == .artifact {
            switch spec.artifactKind {
            case .shared:
                artifactPath = try testStdlibArtifactPath()
            case .fresh:
                artifactPath = try StdlibArtifactRegressionTests.buildStdlibArtifact()
            }
        } else {
            artifactPath = nil
        }
        let options = CompilerOptions(
            moduleName: spec.moduleName,
            inputs: [input.path],
            outputPath: output,
            emit: .executable,
            target: TargetTriple.hostDefault(),
            optLevel: try #require(OptimizationLevel(rawValue: invocation.optimization)),
            includeStdlib: invocation.surface == .source,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(
            makeTestDriver().runForTesting(options: options),
            context: invocation.testDescription
        )
        #expect(try Data(contentsOf: input) == originalInput, "\(invocation.testDescription): compiler modified the source input")

        let result = try CommandRunner.run(executable: output, arguments: [], timeout: spec.runTimeout)
        #expect(result.exitCode == 0, "\(invocation.testDescription): \(result.stderr)")
        if spec.expectsEmptyStderr {
            #expect(result.stderr.isEmpty, "\(invocation.testDescription): \(result.stderr)")
        }
        let stdout = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
        let expected = spec.expectedOutput.replacingOccurrences(of: "\r\n", with: "\n")
        #expect(stdout == expected, "\(invocation.testDescription)")
    }
}

@Suite(.serialized)
struct DiffCaseExecutionTests0 {
    @Test(arguments: DiffCaseExecutionManifest.invocations(shard: 0))
    func markedDiffCasesExecuteAcrossStdlibSurfaces(invocation: DiffCaseExecutionInvocation) throws {
        try DiffCaseExecutionRunner.run(invocation: invocation)
    }
}

@Suite(.serialized)
struct DiffCaseExecutionTests1 {
    @Test(arguments: DiffCaseExecutionManifest.invocations(shard: 1))
    func markedDiffCasesExecuteAcrossStdlibSurfaces(invocation: DiffCaseExecutionInvocation) throws {
        try DiffCaseExecutionRunner.run(invocation: invocation)
    }
}

@Suite(.serialized)
struct DiffCaseExecutionTests2 {
    @Test(arguments: DiffCaseExecutionManifest.invocations(shard: 2))
    func markedDiffCasesExecuteAcrossStdlibSurfaces(invocation: DiffCaseExecutionInvocation) throws {
        try DiffCaseExecutionRunner.run(invocation: invocation)
    }
}

@Suite(.serialized)
struct DiffCaseExecutionTests3 {
    @Test(arguments: DiffCaseExecutionManifest.invocations(shard: 3))
    func markedDiffCasesExecuteAcrossStdlibSurfaces(invocation: DiffCaseExecutionInvocation) throws {
        try DiffCaseExecutionRunner.run(invocation: invocation)
    }
}

@Suite(.serialized)
struct DiffCaseExecutionTests4 {
    @Test(arguments: DiffCaseExecutionManifest.invocations(shard: 4))
    func markedDiffCasesExecuteAcrossStdlibSurfaces(invocation: DiffCaseExecutionInvocation) throws {
        try DiffCaseExecutionRunner.run(invocation: invocation)
    }
}

@Suite(.serialized)
struct DiffCaseExecutionTests5 {
    @Test(arguments: DiffCaseExecutionManifest.invocations(shard: 5))
    func markedDiffCasesExecuteAcrossStdlibSurfaces(invocation: DiffCaseExecutionInvocation) throws {
        try DiffCaseExecutionRunner.run(invocation: invocation)
    }
}

@Suite(.serialized)
struct DiffCaseExecutionTests6 {
    @Test(arguments: DiffCaseExecutionManifest.invocations(shard: 6))
    func markedDiffCasesExecuteAcrossStdlibSurfaces(invocation: DiffCaseExecutionInvocation) throws {
        try DiffCaseExecutionRunner.run(invocation: invocation)
    }
}

@Suite(.serialized)
struct DiffCaseExecutionTests7 {
    @Test(arguments: DiffCaseExecutionManifest.invocations(shard: 7))
    func markedDiffCasesExecuteAcrossStdlibSurfaces(invocation: DiffCaseExecutionInvocation) throws {
        try DiffCaseExecutionRunner.run(invocation: invocation)
    }
}

extension StdlibArtifactRegressionTests {
    @Test(arguments: DiffCaseExecutionManifest.artifactInvocations)
    func markedDiffCasesExecuteThroughPrecompiledStdlibArtifact(invocation: DiffCaseExecutionInvocation) throws {
        try DiffCaseExecutionRunner.run(invocation: invocation)
    }
}
#endif
