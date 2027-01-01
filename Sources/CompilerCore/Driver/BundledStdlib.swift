import Foundation

package enum BundledStdlib {
    internal enum LoadError: Error, CustomStringConvertible {
        case resourcePathMissing
        case resourceDirectoryMissing(path: String)
        case enumerationFailed(path: String)
        case readFailed(path: String)
        case templateExpansionFailed(path: String, reason: String)

        var description: String {
            switch self {
            case .resourcePathMissing:
                return "Bundled stdlib resources are missing: resource path is not available."
            case .resourceDirectoryMissing(let path):
                return "Bundled stdlib resource directory not found: \(path)"
            case .enumerationFailed(let path):
                return "Failed to enumerate bundled stdlib resources at \(path)."
            case .readFailed(let path):
                return "Failed to read bundled stdlib source: \(path)"
            case .templateExpansionFailed(let path, let reason):
                return "Failed to expand bundled stdlib template \(path): \(reason)"
            }
        }
    }

    /// The Stdlib directory belongs to the CompilerCore resource bundle.
    package static func stdlibResourceRoot() throws -> URL {
        guard let resources = Bundle.module.resourcePath else {
            throw LoadError.resourcePathMissing
        }
        return URL(fileURLWithPath: resources).appendingPathComponent("Stdlib")
    }

    package static func wasmStdlibSources(
        resourcePath: String,
        profile: StdlibProfile
    ) throws -> [(path: String, contents: Data)] {
        try collectBundledStdlibSources(resourcePath: resourcePath, profile: profile, forWasmTarget: true)
    }

    internal static func collectBundledStdlibSources(
        resourcePath: String? = Bundle.module.resourcePath,
        profile: StdlibProfile = .full,
        forWasmTarget: Bool = false
    ) throws -> [(path: String, contents: Data)] {
        guard let resourcePath else {
            throw LoadError.resourcePathMissing
        }

        let stdlibDir = (resourcePath as NSString).appendingPathComponent("Stdlib")
        let fm = FileManager.default

        var isDirectory: ObjCBool = false
        let dirExists = fm.fileExists(atPath: stdlibDir, isDirectory: &isDirectory) && isDirectory.boolValue
        guard dirExists else {
            throw LoadError.resourceDirectoryMissing(path: stdlibDir)
        }

        guard let enumerator = fm.enumerator(atPath: stdlibDir) else {
            throw LoadError.enumerationFailed(path: stdlibDir)
        }

        var relativePaths: [String] = []
        var templatePaths: [String] = []
        while let path = enumerator.nextObject() as? String {
            // `jvm/` holds JVM-backend declaration stubs; `wasm/` holds the
            // wasm-target source set (kotlin.wasm APIs). Each is compiled only
            // for its own target. Native-only runtime bridges and templates
            // live in native/ and must never be injected for Wasm.
            if path.hasPrefix("jvm/") { continue }
            if forWasmTarget, path.hasPrefix("native/") { continue }
            if !forWasmTarget, path.hasPrefix("wasm/") { continue }
            if path.hasSuffix(".kt") {
                relativePaths.append(String(path.dropLast(3)))
            } else if path.hasSuffix(BundledStdlibTemplate.fileSuffix) {
                templatePaths.append(path)
            }
        }
        relativePaths.sort()
        templatePaths.sort()

        var bundledSources: [(path: String, contents: Data)] = []
        func add(relativePath: String, contents: Data) {
            if profile != .full, !profile.includes(source: contents) {
                return
            }
            bundledSources.append((path: "__bundled_\(relativePath).kt", contents: contents))
        }
        for relativePath in relativePaths {
            let fullPath = (stdlibDir as NSString).appendingPathComponent(relativePath + ".kt")
            guard let data = fm.contents(atPath: fullPath) else {
                throw LoadError.readFailed(path: fullPath)
            }
            add(relativePath: relativePath, contents: data)
        }
        var claimedPaths = Set(relativePaths)
        for templatePath in templatePaths {
            let fullPath = (stdlibDir as NSString).appendingPathComponent(templatePath)
            guard let data = fm.contents(atPath: fullPath) else {
                throw LoadError.readFailed(path: fullPath)
            }
            for output in try BundledStdlibTemplate.expand(data, at: templatePath, forWasmTarget: forWasmTarget) {
                guard claimedPaths.insert(output.relativePath).inserted else {
                    throw LoadError.templateExpansionFailed(
                        path: templatePath,
                        reason: "output \(output.relativePath).kt collides with another bundled source"
                    )
                }
                add(relativePath: output.relativePath, contents: output.contents)
            }
        }

        return bundledSources.sorted(by: { $0.path < $1.path })
    }

    private struct SourceSelection: Hashable {
        let profile: StdlibProfile
        let forWasmTarget: Bool
    }

    private final class ProfileCache: @unchecked Sendable {
        private let lock = NSLock()
        private var sources: [SourceSelection: [(path: String, contents: Data)]] = [:]
        private var hashes: [SourceSelection: String] = [:]

        func sources(for selection: SourceSelection) -> [(path: String, contents: Data)] {
            lock.lock()
            defer { lock.unlock() }
            if let cached = sources[selection] { return cached }
            let loaded = (try? BundledStdlib.collectBundledStdlibSources(
                profile: selection.profile, forWasmTarget: selection.forWasmTarget
            )) ?? []
            sources[selection] = loaded
            return loaded
        }

        func hash(for selection: SourceSelection) -> String {
            let loaded = sources(for: selection)
            lock.lock()
            defer { lock.unlock() }
            if let cached = hashes[selection] { return cached }
            let value = BundledStdlib.manifestHash(for: loaded, selection: selection)
            hashes[selection] = value
            return value
        }
    }

    private static let profileCache = ProfileCache()

    package static func bundledStdlibSources(
        profile: StdlibProfile = .full
    ) -> [(path: String, contents: Data)] {
        profileCache.sources(for: SourceSelection(profile: profile, forWasmTarget: false))
    }

    package static func manifestHash(
        profile: StdlibProfile = .full, forWasmTarget: Bool = false
    ) -> String {
        profileCache.hash(for: SourceSelection(profile: profile, forWasmTarget: forWasmTarget))
    }

    // Uncached resource fixture uses precisely the same selection and hash
    // material as the production process-cached entry point.
    internal static func manifestHash(
        resourcePath: String, profile: StdlibProfile, forWasmTarget: Bool
    ) throws -> String {
        let sources = try collectBundledStdlibSources(
            resourcePath: resourcePath, profile: profile, forWasmTarget: forWasmTarget
        )
        return manifestHash(for: sources, selection: SourceSelection(profile: profile, forWasmTarget: forWasmTarget))
    }

    package static func excludedPackages(for profile: StdlibProfile) -> [String] {
        guard profile != .full else { return [] }
        let kept = Set(bundledStdlibSources(profile: profile).map {
            StdlibProfile.declaredPackage(in: $0.contents)
        })
        let all = Set(bundledStdlibSources(profile: .full).map {
            StdlibProfile.declaredPackage(in: $0.contents)
        })
        return all.subtracting(kept).sorted()
    }

    private static func manifestHash(
        for sources: [(path: String, contents: Data)], selection: SourceSelection
    ) -> String {
        // Preserve the existing Native hash material byte-for-byte. Wasm
        // artifacts previously used the Native source list, so explicitly
        // mark their own source-set hash even if the selected files coincide.
        var hashed = sources + [
            (path: "__metadata_visibility_v2", contents: Data()),
            (path: "__metadata_callback_abi_v1", contents: Data()),
        ]
        if selection.profile != .full {
            hashed.append((path: "__stdlib_profile_\(selection.profile.rawValue)", contents: Data()))
        }
        if selection.forWasmTarget {
            hashed.append((path: "__stdlib_target_wasm", contents: Data()))
        }
        var hasher = StableFNV1a64.Hasher()
        for (path, contents) in hashed {
            hasher.update(bytes: path.utf8)
            hasher.update(bytes: contents)
        }
        return hasher.hexString()
    }
}
