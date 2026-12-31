import CompilerCore
import Foundation

public func makeBackendPhases() -> [CompilerPhase] {
    makeBackendPhases(keepLLVMContextAlive: false)
}

public func makeBackendPhases(keepLLVMContextAlive: Bool) -> [CompilerPhase] {
    let session = LLVMBackendSession(keepContextAlive: keepLLVMContextAlive)
    return [CodegenPhase(session: session), LinkPhase(session: session)]
}

extension CodegenPhase: JVMRuntimeJarProviding {
    package func runtimeJar(for options: CompilerOptions) throws -> Data {
        try JVMCodegenPhase.runtimeJar(for: options)
    }
}

public func prefetchBackendLinkInputs(for options: CompilerOptions) {
    guard options.emit == .executable, !options.target.isWasm else { return }
    RuntimeLinkInputPrefetch.shared.start(target: options.target, configuration: .release)
}

final class RuntimeLinkInputPrefetch: @unchecked Sendable {
    typealias Inputs = (objects: [String], linkerCacheDirectory: URL, fingerprint: String)

    static let shared = RuntimeLinkInputPrefetch()

    private struct Slot {
        let target: TargetTriple
        let configuration: RuntimeBuildConfiguration
        var result: Inputs?
        var finished = false
    }

    private let condition = NSCondition()
    private var slot: Slot?

    func start(target: TargetTriple, configuration: RuntimeBuildConfiguration) {
        condition.lock()
        slot = Slot(target: target, configuration: configuration)
        condition.unlock()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var result: Inputs?
            if let cacheKey = try? CodegenRuntimeSupport.runtimeBuildCacheKey(target: target, configuration: configuration) {
                let manifestURL = CodegenRuntimeSupport.runtimeObjectsManifestURL(
                    in: CodegenRuntimeSupport.runtimeSharedScratchRoot()
                        .appendingPathComponent(cacheKey, isDirectory: true),
                    configuration: configuration
                )
                if FileManager.default.fileExists(atPath: manifestURL.path) {
                    result = try? CodegenRuntimeSupport.runtimeLinkInputs(target: target, configuration: configuration)
                }
            }
            condition.lock()
            if slot?.target == target, slot?.configuration == configuration {
                slot?.result = result
                slot?.finished = true
            }
            condition.broadcast()
            condition.unlock()
        }
    }

    func take(target: TargetTriple, configuration: RuntimeBuildConfiguration) -> Inputs? {
        condition.lock()
        defer { condition.unlock() }
        while let current = slot, current.target == target, current.configuration == configuration {
            if current.finished {
                slot = nil
                guard let result = current.result else { return nil }
                let manifestURL = CodegenRuntimeSupport.runtimeObjectsManifestURL(
                    in: CodegenRuntimeSupport.runtimeSharedScratchRoot()
                        .appendingPathComponent(result.fingerprint, isDirectory: true),
                    configuration: configuration
                )
                guard CodegenRuntimeSupport.manifestValidatedRuntimeObjectPaths(manifestURL: manifestURL) == result.objects
                else { return nil }
                return result
            }
            condition.wait()
        }
        return nil
    }
}

/// Read-only by design — it must never trigger a runtime build.
public func incrementalEnvironmentFingerprint(for options: CompilerOptions) -> [String] {
    var parts = NativeObjectDependencies.incrementalFingerprint(for: options)
    guard options.emit == .executable else { return parts }
    let configuration = RuntimeBuildConfiguration.release
    do {
        let cacheKey = try CodegenRuntimeSupport.runtimeBuildCacheKey(
            target: options.target, configuration: configuration
        )
        parts.append("runtimeBuildKey=\(cacheKey)")
        let manifestURL = CodegenRuntimeSupport.runtimeObjectsManifestURL(
            in: CodegenRuntimeSupport.runtimeSharedScratchRoot()
                .appendingPathComponent(cacheKey, isDirectory: true),
            configuration: configuration
        )
        let objects = CodegenRuntimeSupport.manifestValidatedRuntimeObjectPaths(
            manifestURL: manifestURL
        )
        if objects.isEmpty {
            parts.append("runtimeObjects=absent")
        } else {
            for path in objects.sorted() {
                parts.append("runtimeObject=\(path)|\(MacOSLinkerPlan.signature(path) ?? "missing")")
            }
        }
    } catch {
        parts.append("runtime=unavailable:\(error)")
    }
    let swiftcPath = CommandRunner.resolveExecutable("swiftc", fallback: "/usr/bin/swiftc")
    let linkPlanIdentity = MacOSLinkerPlan.cacheIdentity(
        swiftcPath: swiftcPath,
        driverArguments: LinkPhase().linkerDriverArgs(for: options.target),
        environment: ProcessInfo.processInfo.environment
    )
    parts.append("linkPlan=\(linkPlanIdentity)")
    return parts
}
