import CompilerCore
import Foundation
#if canImport(Darwin)
import Darwin
import MachO
#elseif canImport(Glibc)
import Glibc
#endif

package enum CompilerImageIdentity {
    static let imagesBeforeLLVM: [String]? = loadBundledLeanRuntime() ? loadedImagePaths() : nil

    private static let wasmFingerprint = processFingerprint(imagePaths: imagesBeforeLLVM)

    private static let nativeFingerprint = processFingerprint(imagePaths: loadedImagePathsWithLLVM())

    static func processFingerprint(for target: TargetTriple) -> String? {
        target.isWasm ? wasmFingerprint : nativeFingerprint
    }

    private static func processFingerprint(imagePaths: [String]?) -> String? {
        fingerprint(imagePaths: imagePaths, context: [ProcessInfo.processInfo.operatingSystemVersionString])
    }

    static func imagePaths(
        for target: TargetTriple,
        beforeLLVM: () -> [String]? = { imagesBeforeLLVM },
        withLLVM: () -> [String]? = loadedImagePathsWithLLVM
    ) -> [String]? {
        target.isWasm ? beforeLLVM() : withLLVM()
    }

    private static func loadedImagePathsWithLLVM() -> [String]? {
        guard imagesBeforeLLVM != nil, let llvm = LLVMCAPIBindings.loadUsable() else { return nil }
        return withExtendedLifetime(llvm) { loadedImagePaths() }
    }

    static func fingerprint(imagePaths: [String]?, context: [String]) -> String? {
        guard let imagePaths, !imagePaths.isEmpty else { return nil }
        var digests: [String] = []
        for path in imagePaths {
            let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            guard let digest = stableFileHash(resolved) else { return nil }
            digests.append(digest)
        }
        return combined(["compiler-image-v1"] + context + digests.sorted())
    }

    static func targetFingerprint(
        _ imageFingerprint: String,
        target: TargetTriple,
        profile: StdlibProfile,
        resourcePath: String? = try? BundledStdlib.stdlibResourceRoot().deletingLastPathComponent().path
    ) -> String? {
        guard target.isWasm else { return imageFingerprint }
        guard let resourcePath,
              let sources = try? BundledStdlib.wasmStdlibSources(resourcePath: resourcePath, profile: profile)
        else { return nil }
        return combined([imageFingerprint] + sources.flatMap { source in
            [source.path, FileFingerprint.compute(for: source.path, contents: source.contents).contentHash]
        })
    }

    private static func loadedImagePaths() -> [String]? {
        if let inserted = ProcessInfo.processInfo.environment["DYLD_INSERT_LIBRARIES"], !inserted.isEmpty {
            return nil
        }
        #if canImport(Darwin)
        var paths: [String] = []
        for index in 0 ..< _dyld_image_count() {
            guard let name = _dyld_get_image_name(index) else { return nil }
            let path = String(cString: name)
            if path.hasPrefix("/usr/lib/") || path.hasPrefix("/System/") { continue }
            paths.append(path)
        }
        return paths
        #elseif canImport(Glibc)
        guard let maps = try? String(contentsOfFile: "/proc/self/maps", encoding: .utf8),
              case .success(let paths) = TestStdlibCompilerIdentity.linuxExecutableMappingsDetailed(maps)
        else { return nil }
        return paths
        #else
        return nil
        #endif
    }

    package static func stableFileHash(_ path: String) -> String? {
        let fm = FileManager.default
        guard let before = try? fm.attributesOfItem(atPath: path),
              before[.type] as? FileAttributeType == .typeRegular,
              let changeBefore = fileChangeTime(path),
              let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
        else { return nil }
        let digest = FileFingerprint.platformSHA256Hex(data)
        guard let changeAfter = fileChangeTime(path), changeBefore.0 == changeAfter.0,
              changeBefore.1 == changeAfter.1,
              let after = try? fm.attributesOfItem(atPath: path),
              (before[.size] as? NSNumber) == (after[.size] as? NSNumber),
              (before[.modificationDate] as? Date) == (after[.modificationDate] as? Date),
              (before[.systemFileNumber] as? NSNumber) == (after[.systemFileNumber] as? NSNumber)
        else { return nil }
        return digest
    }

    private static func fileChangeTime(_ path: String) -> (Int64, Int64)? {
        #if canImport(Darwin)
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return (Int64(info.st_ctimespec.tv_sec), Int64(info.st_ctimespec.tv_nsec))
        #elseif canImport(Glibc)
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        return (Int64(info.st_ctim.tv_sec), Int64(info.st_ctim.tv_nsec))
        #else
        return nil
        #endif
    }

    private static func combined(_ parts: [String]) -> String {
        let joined = parts.map { "\($0.utf8.count):\($0)" }.joined()
        return FileFingerprint.compute(for: "compiler-image-identity", contents: Data(joined.utf8)).contentHash
    }
}
