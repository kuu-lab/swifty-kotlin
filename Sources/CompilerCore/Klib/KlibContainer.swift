import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

package struct KlibContainer {
    enum Storage {
        case archive(ZipArchive)
        case directory(root: URL)
    }

    package let component: String
    private let storage: Storage

    package init(path: String) throws {
        try self.init(path: path, maximumArchiveBytes: ZipArchive.defaultMaximumTotalBytes)
    }

    init(path: String, maximumArchiveBytes: Int) throws {
        let url = URL(fileURLWithPath: path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            throw KlibFormatError.unreadableContainer(path)
        }
        if isDirectory.boolValue {
            component = try Self.pickComponent(
                names: FileManager.default.subpaths(atPath: path) ?? [],
                hasManifest: { name in
                    var flag: ObjCBool = false
                    let manifestPath = url.appendingPathComponent("\(name)/manifest").path
                    return FileManager.default.fileExists(atPath: manifestPath, isDirectory: &flag)
                        && !flag.boolValue
                }
            )
            storage = .directory(root: url)
        } else {
            let archive = try ZipArchive(bytes: Self.readPackedArchive(path, maximumBytes: maximumArchiveBytes))
            component = try Self.pickComponent(
                names: archive.entries.map(\.name),
                hasManifest: { name in
                    archive.entry(named: "\(name)/manifest") != nil
                }
            )
            storage = .archive(archive)
        }
    }

    private static func readPackedArchive(_ path: String, maximumBytes: Int) throws -> [UInt8] {
        // Check before opening a potentially special file, then validate the
        // actual descriptor again before reading anything. Preserve symlinks
        // whose target is a regular archive, as with the old Data reader.
        func validate(_ info: stat) throws {
            guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), info.st_size >= 0 else {
                throw KlibFormatError.unreadableContainer(path)
            }
            guard maximumBytes >= 0, UInt64(info.st_size) <= UInt64(maximumBytes) else {
                throw KlibFormatError.archiveExpansionLimit("packed archive exceeds \(maximumBytes) bytes")
            }
        }

        var info = stat()
        guard stat(path, &info) == 0 else { throw KlibFormatError.unreadableContainer(path) }
        try validate(info)
        // Nonblocking open avoids waiting on a FIFO substituted after stat.
        let fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw KlibFormatError.unreadableContainer(path) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        guard fstat(fd, &info) == 0 else { throw KlibFormatError.unreadableContainer(path) }
        try validate(info)

        return try readPackedArchiveChunks(maximumBytes: maximumBytes) { count in
            try handle.read(upToCount: count)
        }
    }

    // The file can grow after fstat. Bound each read and reject an extra byte
    // at the limit before appending it. No unbounded or size-based initial read.
    static func readPackedArchiveChunks(
        maximumBytes: Int, readChunk: (Int) throws -> Data?
    ) throws -> [UInt8] {
        guard maximumBytes >= 0 else {
            throw KlibFormatError.archiveExpansionLimit("packed archive exceeds \(maximumBytes) bytes")
        }
        var bytes: [UInt8] = []
        while true {
            let remaining = maximumBytes - bytes.count
            let request = remaining == 0 ? 1 : min(remaining, 64 * 1024)
            guard let chunk = try readChunk(request), !chunk.isEmpty else { return bytes }
            guard chunk.count <= remaining else {
                throw KlibFormatError.archiveExpansionLimit("packed archive exceeds \(maximumBytes) bytes")
            }
            bytes.append(contentsOf: chunk)
        }
    }

    package func manifest() throws -> KlibManifest {
        let bytes = try read("manifest")
        return try KlibManifest(contents: String(decoding: bytes, as: UTF8.self))
    }

    package func entryPaths() -> [String] {
        let prefix = component + "/"
        switch storage {
        case .archive(let archive):
            return archive.entries.compactMap { entry in
                guard !entry.isDirectory, entry.name.hasPrefix(prefix) else { return nil }
                return String(entry.name.dropFirst(prefix.count))
            }
        case .directory(let root):
            let componentPath = root.appendingPathComponent(component).path
            guard let subpaths = FileManager.default.subpaths(atPath: componentPath) else { return [] }
            return subpaths.filter { subpath in
                var isDirectory: ObjCBool = false
                return FileManager.default.fileExists(
                    atPath: componentPath + "/" + subpath, isDirectory: &isDirectory
                ) && !isDirectory.boolValue
            }.map { $0.replacingOccurrences(of: "\\", with: "/") }.sorted()
        }
    }

    package func contains(_ relativePath: String) -> Bool {
        switch storage {
        case .archive(let archive):
            guard let entry = archive.entry(named: component + "/" + relativePath) else { return false }
            return !entry.isDirectory
        case .directory:
            guard resolvedDirectoryURL(relativePath) != nil else { return false }
            return true
        }
    }

    package func read(_ relativePath: String) throws -> [UInt8] {
        switch storage {
        case .archive(let archive):
            let entryName = component + "/" + relativePath
            guard let entry = archive.entry(named: entryName), !entry.isDirectory else {
                throw KlibFormatError.entryNotFound(entryName)
            }
            return try archive.contents(of: entry)
        case .directory:
            guard let url = resolvedDirectoryURL(relativePath) else {
                throw KlibFormatError.unsafeEntryPath(relativePath)
            }
            guard let data = try? Data(contentsOf: url) else {
                throw KlibFormatError.entryNotFound(relativePath)
            }
            return Array(data)
        }
    }

    private static func pickComponent(
        names: [String],
        hasManifest: (String) -> Bool
    ) throws -> String {
        var seen = Set<String>()
        var candidates: [(name: String, flags: UInt8)] = []
        for name in names {
            guard let slash = name.firstIndex(of: "/") else { continue }
            let top = String(name[..<slash])
            guard seen.insert(top).inserted else { continue }
            let manifestFlag: UInt8 = hasManifest(top) ? 1 : 0
            let defaultFlag: UInt8 = top == "default" ? 2 : 0
            candidates.append((top, manifestFlag | defaultFlag))
        }
        candidates.sort { $0.name < $1.name }

        let result = requireLeanResult(LeanParser.runScan(
            KlibComponentSelectionInput(flags: candidates.map(\.flags))
        ))
        if let index = result.index {
            precondition(index < UInt64(candidates.count))
            return candidates[Int(index)].name
        }
        throw KlibFormatError.invalidKlibLayout("no component with a manifest entry")
    }

    private func resolvedDirectoryURL(_ relativePath: String) -> URL? {
        guard case .directory(let root) = storage else { return nil }
        guard !relativePath.isEmpty, !relativePath.hasPrefix("/") else { return nil }
        let componentRoot = root.appendingPathComponent(component)
            .resolvingSymlinksInPath().standardizedFileURL
        let resolved = componentRoot.appendingPathComponent(relativePath)
            .resolvingSymlinksInPath().standardizedFileURL
        let rootPath = componentRoot.path.hasSuffix("/") ? componentRoot.path : componentRoot.path + "/"
        guard resolved.path.hasPrefix(rootPath),
              FileManager.default.fileExists(atPath: resolved.path)
        else { return nil }
        return resolved
    }
}
