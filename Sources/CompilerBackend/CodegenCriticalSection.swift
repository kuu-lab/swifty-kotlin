import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

import CompilerCore

enum CodegenCriticalSection {
    /// Keep the existing Linux target-machine/optimization/emission
    /// serialization even after registration is made once per image. Removing
    /// or narrowing this lock requires separate LLVM/version/target validation.
    /// Cross-process serialization is unnecessary for this LLVM state.
    static func withLinuxLLVMProcessLock<T>(
        target: TargetTriple,
        profile: LinuxLLVMProcessLockProfile? = nil,
        label: @autoclosure () -> String = "",
        body: () throws -> T
    ) rethrows -> T {
        guard target.os.hasPrefix("linux") else {
            return try body()
        }
        guard let profile else {
            return try withLLVMTargetRegistrationLock(body: body)
        }

        // Observe the same process lock. Profiling never holds its bookkeeping
        // lock while requesting the LLVM lock, and records completion after release.
        let sampleLabel = label()
        let waitStart = profile.beginAttempt()
        linuxLLVMProcessLock.lock()
        let acquired = DispatchTime.now().uptimeNanoseconds
        profile.didAcquire()
        defer {
            let released = DispatchTime.now().uptimeNanoseconds
            linuxLLVMProcessLock.unlock()
            profile.didRelease(label: sampleLabel, start: waitStart, acquired: acquired, released: released)
        }
        return try body()
    }

    /// Target registration happens before exposing the bindings to emission
    /// workers. Share the existing Linux process lock so first registration
    /// of another image cannot overlap an existing Linux codegen operation.
    /// Registration itself is serialized on every host, independently of the
    /// target triple (including Darwin and cross-compilation).
    static func withLLVMTargetRegistrationLock<T>(body: () throws -> T) rethrows -> T {
        linuxLLVMProcessLock.lock()
        defer { linuxLLVMProcessLock.unlock() }
        return try body()
    }

    private static let linuxLLVMProcessLock = NSLock()

    /// Each `kswiftc` process has private temporary inputs, but concurrent Swift
    /// toolchain invocations can still interfere on self-hosted runners. Keep the
    /// complete link operation serialized per target while retaining private
    /// autolink stub directories.
    static func withLinuxExecutableToolchainLock<T>(
        target: TargetTriple,
        body: () throws -> T
    ) throws -> T {
        guard target.os.hasPrefix("linux") else {
            return try body()
        }

        // Per-user directory so another local user cannot pre-create it. Atomic
        // mkdir(0700) plus the ownership check on EEXIST defeats the TOCTOU/symlink
        // hazard of a shared, world-writable temp directory.
        let lockDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-codegen-locks-\(getuid())", isDirectory: true)
        let mkdirResult = lockDirectory.path.withCString { path in
            mkdir(path, S_IRWXU)
        }
        if mkdirResult != 0 {
            if errno == EEXIST {
                try verifyOwnedDirectory(at: lockDirectory)
            } else {
                throw CodegenCriticalSectionError.systemCallFailed("mkdir", errno)
            }
        }

        let targetKey = CodegenRuntimeSupport.stableFNV1a64Hex(CodegenRuntimeSupport.targetTripleString(target))
        let lockURL = lockDirectory.appendingPathComponent("executable-toolchain-\(targetKey).lock")
        // O_NOFOLLOW rejects a planted symlink at the lock-file path; the fstat
        // check below rejects any pre-existing non-regular / attacker-owned file.
        let descriptor = lockURL.path.withCString { path in
            open(path, O_CREAT | O_RDWR | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        }
        guard descriptor >= 0 else {
            throw CodegenCriticalSectionError.systemCallFailed("open", errno)
        }
        defer { close(descriptor) }

        try verifyOwnedRegularFile(descriptor: descriptor)

        guard flock(descriptor, LOCK_EX) == 0 else {
            throw CodegenCriticalSectionError.systemCallFailed("flock", errno)
        }
        defer { _ = flock(descriptor, LOCK_UN) }

        return try body()
    }

    private static func verifyOwnedDirectory(at url: URL) throws {
        var info = stat()
        let result = url.path.withCString { path in
            lstat(path, &info)
        }
        guard result == 0 else {
            throw CodegenCriticalSectionError.systemCallFailed("lstat", errno)
        }
        guard (info.st_mode & S_IFMT) == S_IFDIR else {
            throw CodegenCriticalSectionError.insecureLockDirectory(url.path)
        }
        guard info.st_uid == getuid() else {
            throw CodegenCriticalSectionError.insecureLockDirectory(url.path)
        }
        guard (info.st_mode & (S_IRWXG | S_IRWXO)) == 0 else {
            throw CodegenCriticalSectionError.insecureLockDirectory(url.path)
        }
    }

    private static func verifyOwnedRegularFile(descriptor: Int32) throws {
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            throw CodegenCriticalSectionError.systemCallFailed("fstat", errno)
        }
        guard (info.st_mode & S_IFMT) == S_IFREG else {
            throw CodegenCriticalSectionError.insecureLockFile
        }
        guard info.st_uid == getuid() else {
            throw CodegenCriticalSectionError.insecureLockFile
        }
    }
}

/// Per-emission, opt-in measurements only; no global timing state. Pending
/// attempts are observed immediately before requesting the process lock and
/// immediately after acquisition, not a claim about OS-level waiter count.
final class LinuxLLVMProcessLockProfile: @unchecked Sendable {
    struct Sample {
        let label: String
        let waitStart: UInt64
        let acquired: UInt64
        let released: UInt64
    }

    private let lock = NSLock()
    private var pending = 0
    private var peak = 0
    private var samples: [Sample] = []

    fileprivate func beginAttempt() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        pending += 1
        peak = max(peak, pending)
        return DispatchTime.now().uptimeNanoseconds
    }

    fileprivate func didAcquire() {
        lock.lock()
        pending -= 1
        lock.unlock()
    }

    fileprivate func didRelease(label: String, start: UInt64, acquired: UInt64, released: UInt64) {
        lock.lock()
        samples.append(Sample(label: label, waitStart: start, acquired: acquired, released: released))
        lock.unlock()
    }

    func snapshot() -> (pending: Int, peak: Int, samples: [Sample]) {
        lock.lock()
        defer { lock.unlock() }
        return (pending, peak, samples)
    }

    // Separate final rows rather than backdated PhaseTimer progress events:
    // lock waits overlap, so their sum would not be elapsed codegen time.
    func report(identity: String) {
        let result = snapshot()
        var rows = ["kswiftk-llvm-lock\tconfig\t\(identity)\tpendingPeak=\(result.peak)"]
        for sample in result.samples.sorted(by: { $0.label < $1.label }) {
            rows.append("kswiftk-llvm-lock\tsample\t\(sample.label)\twaitNs=\(sample.acquired - sample.waitStart)\tholdNs=\(sample.released - sample.acquired)")
        }
        FileHandle.standardError.write(Data((rows.joined(separator: "\n") + "\n").utf8))
    }
}

private enum CodegenCriticalSectionError: Error, CustomStringConvertible {
    case systemCallFailed(String, Int32)
    case insecureLockDirectory(String)
    case insecureLockFile

    var description: String {
        switch self {
        case let .systemCallFailed(operation, errorCode):
            return "\(operation) failed: \(String(cString: strerror(errorCode)))"
        case let .insecureLockDirectory(path):
            return "refusing to use lock directory with unexpected ownership or permissions: \(path)"
        case .insecureLockFile:
            return "refusing to use lock file with unexpected type or ownership"
        }
    }
}
