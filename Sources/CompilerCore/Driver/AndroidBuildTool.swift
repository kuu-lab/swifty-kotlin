import Foundation

package enum AndroidBuildTool {
    package static func run(
        tool: String,
        executable: String,
        arguments: [String],
        currentDirectoryPath: String? = nil,
        signingEnvironment: [String: String] = [:],
        phaseTimer: PhaseTimer?,
        subPhaseName: String
    ) throws {
        do {
            _ = try CommandRunner.run(
                executable: executable, arguments: arguments,
                currentDirectoryPath: currentDirectoryPath,
                environmentOverrides: signingEnvironment,
                phaseTimer: phaseTimer, subPhaseName: subPhaseName,
                timeout: 600
            )
        } catch let error as CommandRunnerError {
            let detail = signingEnvironment.isEmpty ? describe(error) : describeSigningFailure(error)
            throw AndroidPackagingError.commandFailed(tool: tool, detail: detail)
        } catch {
            let detail = signingEnvironment.isEmpty ? String(describing: error) : "signing command failed"
            throw AndroidPackagingError.commandFailed(tool: tool, detail: detail)
        }
    }

    private static func describeSigningFailure(_ error: CommandRunnerError) -> String {
        switch error {
        case .launchFailed: "failed to launch"
        case .timedOut: "timed out"
        case let .nonZeroExit(result): "exit \(result.exitCode)"
        }
    }

    private static func describe(_ error: CommandRunnerError) -> String {
        switch error {
        case let .launchFailed(reason):
            return "failed to launch: \(reason)"
        case let .nonZeroExit(result):
            let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let stdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            var output = [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
            if output.count > 4_000 { output = String(output.prefix(4_000)) + "…" }
            return "exit \(result.exitCode)\(output.isEmpty ? "" : ": \(output)")"
        case let .timedOut(reason):
            return "timed out: \(reason)"
        }
    }

    package static func makeWorkDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-android-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
