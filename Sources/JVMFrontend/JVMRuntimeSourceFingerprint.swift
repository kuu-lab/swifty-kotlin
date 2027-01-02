import CompilerCore
import Foundation

/// Content receipt for the checked JVM runtime source producer. Catalog
/// injection remains in Core; the frontend owns the producer's input key.
package enum JVMRuntimeSourceFingerprint {
    package static func runtimePlatformFingerprintParts(at root: URL) throws -> [String] {
        // Enumerated paths use the physical ancestor (including /private/var
        // on macOS). Derive relative keys from that same root.
        let root = CompilerFileSystem.canonicalExistingURL(root) ?? root
        let jvm = root.appendingPathComponent("jvm")
        guard let files = FileManager.default.enumerator(at: jvm, includingPropertiesForKeys: nil) else {
            throw JVMFrontendError(message: "Missing JVM stdlib resources.")
        }
        let sources = files.compactMap { $0 as? URL }.filter(JVMStdlibCatalog.isSourceFile)
        var parts = [FileFingerprint.sha256Hex(try Data(contentsOf: jvm.appendingPathComponent("manifest.json")))]
        let rootDepth = root.pathComponents.count
        for source in sources.sorted(by: { $0.path < $1.path }) {
            parts.append(source.pathComponents.dropFirst(rootDepth).joined(separator: "/"))
            parts.append(FileFingerprint.sha256Hex(try Data(contentsOf: source)))
        }
        return parts
    }

    package static func runtimeSourceFingerprint() throws -> String {
        var parts = try runtimePlatformFingerprintParts(at: JVMStdlibCatalog.resourceRoot())
        let common = try JVMStdlibCatalog.runtimeCommonSourcePaths()
        for path in common.sorted() {
            parts.append(path)
            parts.append(FileFingerprint.sha256Hex(try JVMStdlibCatalog.read(path, commonSource: true)))
        }
        return ContentAddressedStore.makeKey(parts: parts)
    }
}
