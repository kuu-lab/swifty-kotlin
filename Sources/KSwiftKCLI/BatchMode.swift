import CompilerBackend
import CompilerCore
import Foundation

// Manifest: one case per line, tab-separated.
// `<stdout-file>\t<stderr-file>\t<exit-code-file>\t<kswiftc arg>...`.
enum BatchMode {
    static func run(manifestPath: String) -> Int32 {
        guard let text = try? String(contentsOfFile: manifestPath, encoding: .utf8) else {
            FileHandle.standardError.write(Data("Cannot read batch manifest: \(manifestPath)\n".utf8))
            return 1
        }
        KklibBatchSession.isEnabled = true
        KklibSemaSession.isEnabled = true
        let savedOut = dup(STDOUT_FILENO)
        let savedErr = dup(STDERR_FILENO)
        defer {
            dup2(savedOut, STDOUT_FILENO)
            dup2(savedErr, STDERR_FILENO)
            close(savedOut)
            close(savedErr)
        }
        for job in LeanBatchManifestJob.parse(text) {
            let exitCode = withRedirectedOutput(stdout: job.stdout, stderr: job.stderr) {
                CLICompilerService.shared.run(args: job.arguments, reuseJVMClasspath: true)
            }
            try? "\(exitCode)\n".write(toFile: job.exitCode, atomically: true, encoding: .utf8)
        }
        return 0
    }

    private static func withRedirectedOutput(stdout: String, stderr: String, _ body: () -> Int32) -> Int32 {
        fflush(nil)
        let outFD = open(stdout, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        let errFD = open(stderr, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        let savedOut = dup(STDOUT_FILENO)
        let savedErr = dup(STDERR_FILENO)
        if outFD >= 0 { dup2(outFD, STDOUT_FILENO) }
        if errFD >= 0 { dup2(errFD, STDERR_FILENO) }
        let code = body()
        fflush(nil)
        dup2(savedOut, STDOUT_FILENO)
        dup2(savedErr, STDERR_FILENO)
        for fd in [outFD, errFD, savedOut, savedErr] where fd >= 0 { close(fd) }
        return code
    }
}
