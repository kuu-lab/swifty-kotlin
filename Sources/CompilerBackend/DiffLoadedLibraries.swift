import CompilerCore
import Foundation

#if canImport(Darwin)
import MachO
#elseif canImport(Glibc)
import Glibc
#endif

enum DiffLoadedLibraries {
    static func current(excluding executable: String) -> [(String, String)]? {
        let paths: [String]
        #if canImport(Darwin)
        paths = (0..<_dyld_image_count()).compactMap { index in
            _dyld_get_image_name(index).map { String(cString: $0) }
        }
        #elseif os(Linux)
        guard let maps = readToEndOfFile("/proc/self/maps") else { return nil }
        paths = linuxMappedPaths(maps)
        #else
        return nil
        #endif
        let excluded = URL(fileURLWithPath: executable).resolvingSymlinksInPath().path
        var unique: Set<String> = []
        for path in paths {
            guard path.hasPrefix("/") else { return nil }
            guard !path.hasSuffix(" (deleted)") else { return nil }
            let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            if resolved == excluded { continue }
            #if canImport(Darwin)
            if isSystemLibrary(resolved) { continue }
            #endif
            unique.insert(resolved)
        }
        var identities: [(String, String)] = []
        for path in unique.sorted() {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: [.mappedIfSafe]) else {
                return nil
            }
            identities.append((path, FileFingerprint.compute(for: path, contents: data).contentHash))
        }
        return identities
    }

    static func isSystemLibrary(_ path: String) -> Bool {
        path.hasPrefix("/System/") || path.hasPrefix("/usr/lib/") || path.hasPrefix("/lib/") || path.hasPrefix("/lib64/")
    }

    #if os(Linux)
    // procfs reports size 0 and returns short reads, and Foundation in Swift 6.3 stops at the first short read.
    private static func readToEndOfFile(_ path: String) -> String? {
        let descriptor = open(path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var bytes: [UInt8] = []
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = chunk.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            bytes.append(contentsOf: chunk[0 ..< count])
        }
        return String(decoding: bytes, as: UTF8.self)
    }
    #endif

    static func linuxMappedPaths(_ maps: String) -> [String] {
        requireLeanResult(linuxMappedPathsWithLean(maps))
    }
}
