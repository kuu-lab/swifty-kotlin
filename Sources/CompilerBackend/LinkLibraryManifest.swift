import CompilerCore
import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

enum LinkLibraryManifest {
    static let maximumBytes = 32 * 1024 * 1024

    static func load(
        in root: URL,
        read: (Int32, Int) throws -> StdlibArtifactCache.ManifestRead = StdlibArtifactCache.readManifest(descriptor:limit:)
    ) throws -> LibraryManifest? {
        let manifest = root.appendingPathComponent("manifest.json")
        var original = stat()
        guard let file = CompilerFileSystem.containedURL(relativePath: "manifest.json", under: root),
              lstat(file.path, &original) == 0, original.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG)
        else { return nil }

        let changed = CompilerPipelineError.invalidInput("Library manifest changed or became unreadable during linking at \(manifest.path)")
        let components = file.pathComponents.dropFirst(root.pathComponents.count)
        guard let filename = components.last else { throw changed }
        let directoryFlags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var directory = open(root.path, directoryFlags)
        guard directory >= 0 else { throw changed }
        defer { close(directory) }
        for component in components.dropLast() {
            let next = openat(directory, component, directoryFlags)
            guard next >= 0 else { throw changed }
            close(directory)
            directory = next
        }
        let descriptor = openat(directory, filename, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw changed }
        defer { close(descriptor) }

        var info = stat()
        guard fstat(descriptor, &info) == 0, matches(info, original) else { throw changed }
        switch try read(descriptor, maximumBytes) {
        case .unavailable:
            throw changed
        case .tooLarge:
            throw CompilerPipelineError.invalidInput("Library manifest exceeds \(maximumBytes) bytes at \(manifest.path)")
        case let .data(bytes):
            guard bytes.count == original.st_size,
                  fstat(descriptor, &info) == 0, matches(info, original),
                  manifest.resolvingSymlinksInPath().standardizedFileURL.path == file.path,
                  lstat(file.path, &info) == 0, matches(info, original)
            else { throw changed }
            return try? JSONDecoder().decode(LibraryManifest.self, from: bytes)
        }
    }

    private static func matches(_ current: stat, _ original: stat) -> Bool {
        func times(_ info: stat) -> (Int, Int, Int, Int) {
            #if canImport(Darwin)
            let modified = info.st_mtimespec
            let changed = info.st_ctimespec
            #else
            let modified = info.st_mtim
            let changed = info.st_ctim
            #endif
            return (modified.tv_sec, modified.tv_nsec, changed.tv_sec, changed.tv_nsec)
        }
        return current.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG)
            && current.st_dev == original.st_dev && current.st_ino == original.st_ino
            && current.st_size == original.st_size && times(current) == times(original)
    }
}
