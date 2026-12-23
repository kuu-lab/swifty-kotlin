@testable import CompilerCore
import Foundation

// HotSpot can print an hsperfdata lock warning on stdout before main, even
// when the program succeeds. Keep the stdout oracle exact by disabling this
// unused JVM monitoring feature for test processes rather than filtering output.
enum JVMTestLaunchOptions {
    private static let perfDataSupport = JVMPerfDataSupportCache()

    static func arguments(executable: String, arguments: [String]) -> [String] {
        addingPerfDataSuppression(
            to: arguments,
            environment: ProcessInfo.processInfo.environment
        ) {
            perfDataSupport.supportsDisablingPerfData(executable)
        }
    }

    static func addingPerfDataSuppression(
        to arguments: [String],
        environment: [String: String],
        supportsDisablingPerfData: () -> Bool
    ) -> [String] {
        // Existing explicit VM configuration belongs to the caller. Do not
        // override it, or mutate JAVA_TOOL_OPTIONS and similar variables.
        let optionEnvironment = ["JDK_JAVA_OPTIONS", "JAVA_TOOL_OPTIONS", "_JAVA_OPTIONS", "JDK_AOT_VM_OPTIONS"]
        let configured = arguments + optionEnvironment.compactMap { environment[$0] }
        if configured.contains(where: { option in
            option.contains("-XX:+UsePerfData")
                || option.contains("-XX:-UsePerfData")
                || option.contains("-XX:UsePerfData=")
                || option.contains("-XX:+PerfDisableSharedMem")
                || option.contains("-XX:-PerfDisableSharedMem")
                || option.contains("-XX:Flags=")
        }) {
            return arguments
        }
        guard supportsDisablingPerfData() else { return arguments }
        return ["-XX:-UsePerfData"] + arguments
    }
}

private final class JVMPerfDataSupportCache: @unchecked Sendable {
    private let lock = NSLock()
    private var supported: [String: Bool] = [:]

    func supportsDisablingPerfData(_ executable: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let known = supported[executable] {
            return known
        }
        // Probe the selected executable instead of assuming every Java VM
        // implements this HotSpot flag. This runs no test program; its output is
        // not part of the oracle and unsupported launchers continue unchanged.
        let result = try? CommandRunner.run(
            executable: executable,
            arguments: ["-XX:-UsePerfData", "-version"],
            timeout: 10
        )
        let available = result?.exitCode == 0
        supported[executable] = available
        return available
    }
}

extension CommandResult {
    var withoutJavaLauncherNotes: CommandResult {
        withoutJavaLauncherNotes(environment: ProcessInfo.processInfo.environment)
    }

    func withoutJavaLauncherNotes(environment: [String: String]) -> CommandResult {
        var stderr = self.stderr
        let notes = javaLauncherNoteCandidates(in: environment)
        // The launcher/VM print each note at most once, before program output;
        // consume each candidate once so program output resembling a note is kept.
        var consumed = Set<Int>()
        var removedAny = true
        while removedAny {
            removedAny = false
            for (index, note) in notes.enumerated() where !consumed.contains(index) && stderr.hasPrefix(note) {
                stderr.removeFirst(note.count)
                consumed.insert(index)
                removedAny = true
            }
        }
        guard stderr != self.stderr else { return self }
        return CommandResult(exitCode: exitCode, stdout: stdout, stderr: stderr)
    }
}

private func javaLauncherNoteCandidates(in environment: [String: String]) -> [String] {
    var notes: [String] = []
    if let value = environment["JDK_JAVA_OPTIONS"] {
        notes.append("NOTE: Picked up JDK_JAVA_OPTIONS: \(value)\n")
    }
    for name in ["JAVA_TOOL_OPTIONS", "_JAVA_OPTIONS", "JDK_AOT_VM_OPTIONS"] {
        if let value = environment[name] {
            notes.append("Picked up \(name): \(value)\n")
        }
    }
    return notes
}
