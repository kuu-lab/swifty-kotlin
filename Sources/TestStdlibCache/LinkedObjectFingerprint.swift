import CompilerBackend
import CompilerCore
import Foundation

#if canImport(Darwin)
import Darwin
#endif

struct LinkedObjectsUnavailable: Error, CustomStringConvertible, Equatable {
    let description: String
}

struct MachOImage {
    var uuid: Data?
    var objectPaths: [String] = []
}

enum LinkedObjectFingerprint {
    static let compilerModules: Set<String> = [
        "CSHA256",
        "CompilerBackend",
        "CompilerCore",
        "CompilerJVMABI",
        "CompilerProcessSupport",
        "CompilerSyntaxModel",
        "RuntimeABI",
        "SHA256Support",
        "TestStdlibCache",
    ]

    static let requiredModules: Set<String> = ["CompilerBackend", "CompilerCore"]

    static let unaffectingModules: Set<String> = [
        "CSQLite",
        "CompilerBackendTests",
        "CompilerCoreFrontendTests",
        "CompilerCoreKIRLoweringTests",
        "CompilerCoreSemaTests",
        "CompilerCoreTests",
        "CompilerProcessSupportTests",
        "CompilerTestSupport",
        "GoldenHarnessSupport",
        "KSwiftKCLI",
        "KSwiftKCLITests",
        "KSwiftKPackageDiscoveredTests",
        "KSwiftKPackageTests",
        "KSwiftLSPCLI",
        "LSPServer",
        "LSPServerTests",
        "Runtime",
        "RuntimeCAtomics",
        "RuntimeTests",
    ]

    static func fingerprint(imageURL: URL?, loadedUUID: Data?) throws -> String {
        guard let imageURL else {
            throw LinkedObjectsUnavailable(description: "the test binary could not be located")
        }
        guard let imageStamp = stamp(imageURL.path),
              let data = try? Data(contentsOf: imageURL, options: .mappedIfSafe),
              let image = data.withUnsafeBytes({ parse($0, readsDebugMap: true) }),
              !image.objectPaths.isEmpty
        else {
            throw LinkedObjectsUnavailable(description: "the test binary has no readable debug map")
        }
        guard let loadedUUID, image.uuid == loadedUUID else {
            throw LinkedObjectsUnavailable(description: "the test binary on disk is not the one that is running")
        }

        var compilerObjects: [String] = []
        var seenModules: Set<String> = []
        for path in Set(image.objectPaths) {
            guard let module = module(ofObject: path) else {
                throw LinkedObjectsUnavailable(description: "no module name in object path \(path)")
            }
            if compilerModules.contains(module) {
                compilerObjects.append(path)
                seenModules.insert(module)
            } else if !unaffectingModules.contains(module) {
                throw LinkedObjectsUnavailable(description: "unknown module \(module)")
            }
        }
        guard requiredModules.isSubset(of: seenModules) else {
            throw LinkedObjectsUnavailable(description: "compiler modules are not linked into the test binary")
        }

        var digests: [String] = []
        for path in try linkedObjects(listed: compilerObjects, seenModules: seenModules) {
            guard let digest = CompilerImageIdentity.stableFileHash(path) else {
                throw LinkedObjectsUnavailable(description: "linked object is missing or unreadable: \(path)")
            }
            guard let objectStamp = stamp(path),
                  objectStamp.modified <= imageStamp.modified,
                  objectStamp.changed <= imageStamp.modified
            else {
                throw LinkedObjectsUnavailable(description: "linked object changed after the test binary was linked: \(path)")
            }
            digests.append(digest)
        }
        guard let finalStamp = stamp(imageURL.path), finalStamp == imageStamp else {
            throw LinkedObjectsUnavailable(description: "the test binary changed while it was being read")
        }
        let digest = FileFingerprint.compute(
            for: "test-stdlib-linked-objects",
            contents: Data(digests.sorted().joined(separator: "\n").utf8)
        ).contentHash
        return "linked-objects-v1|\(digest)"
    }

    static func module(ofObject path: String) -> String? {
        moduleDirectory(ofObject: path).map { module(ofDirectory: ($0 as NSString).lastPathComponent) }
    }

    private static func moduleDirectory(ofObject path: String) -> String? {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard let index = components.dropLast().lastIndex(where: { $0.hasSuffix(".build") && $0 != ".build" }) else {
            return nil
        }
        return components[...index].joined(separator: "/")
    }

    private static func module(ofDirectory directory: String) -> String {
        var name = directory.dropLast(".build".count)
        if name.hasSuffix("-t") || name.hasSuffix("-p") {
            name = name.dropLast(2)
        }
        return String(name)
    }

    private static func linkedObjects(listed: [String], seenModules: Set<String>) throws -> Set<String> {
        let directories = Set(listed.compactMap(moduleDirectory(ofObject:)))
        var objects = Set(listed)
        for directory in directories {
            objects.formUnion(try objectFiles(under: directory))
        }
        for parent in Set(directories.map { ($0 as NSString).deletingLastPathComponent }) {
            for entry in try contents(of: parent) where entry.hasSuffix(".build") {
                let name = module(ofDirectory: entry)
                guard compilerModules.contains(name), !seenModules.contains(name) else { continue }
                guard try objectFiles(under: (parent as NSString).appendingPathComponent(entry)).isEmpty else {
                    throw LinkedObjectsUnavailable(description: "no object of \(name) is in the debug map")
                }
            }
        }
        return objects
    }

    private static func objectFiles(under directory: String) throws -> [String] {
        try contents(of: directory, recursively: true)
            .filter { $0.hasSuffix(".o") }
            .map { (directory as NSString).appendingPathComponent($0) }
    }

    private static func contents(of directory: String, recursively: Bool = false) throws -> [String] {
        let fileManager = FileManager.default
        do {
            return recursively
                ? try fileManager.subpathsOfDirectory(atPath: directory)
                : try fileManager.contentsOfDirectory(atPath: directory)
        } catch {
            throw LinkedObjectsUnavailable(description: "could not list \(directory)")
        }
    }

    static func parse(_ bytes: UnsafeRawBufferPointer, readsDebugMap: Bool) -> MachOImage? {
        func word(_ offset: Int) -> Int? {
            guard offset >= 0, offset <= bytes.count - 4 else { return nil }
            return Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
        }

        let magic64 = 0xFEED_FACF
        let symbolTableCommand = 0x2
        let uuidCommand = 0x1B
        let objectSymbolType: UInt8 = 0x66
        guard word(0) == magic64, let commandCount = word(16) else { return nil }

        var image = MachOImage()
        var offset = 32
        for _ in 0 ..< commandCount {
            guard let command = word(offset), let size = word(offset + 4), size >= 8 else { return nil }
            if command == uuidCommand {
                guard offset + 24 <= bytes.count else { return nil }
                image.uuid = Data(bytes[offset + 8 ..< offset + 24])
            } else if command == symbolTableCommand, readsDebugMap {
                guard let symbolOffset = word(offset + 8), let symbolCount = word(offset + 12),
                      let stringOffset = word(offset + 16), let stringSize = word(offset + 20),
                      symbolOffset + symbolCount * 16 <= bytes.count,
                      stringOffset + stringSize <= bytes.count
                else { return nil }
                let stringEnd = stringOffset + stringSize
                for index in 0 ..< symbolCount {
                    let entry = symbolOffset + index * 16
                    guard bytes[entry + 4] == objectSymbolType, let nameOffset = word(entry) else { continue }
                    let start = stringOffset + nameOffset
                    guard start < stringEnd, let end = bytes[start ..< stringEnd].firstIndex(of: 0) else { return nil }
                    var path = String(decoding: bytes[start ..< end], as: UTF8.self)
                    if path.hasSuffix(")"), let member = path.lastIndex(of: "(") {
                        path = String(path[..<member])
                    }
                    image.objectPaths.append(path)
                }
            }
            offset += size
        }
        return image
    }

    private struct Stamp: Equatable {
        let modified: Double
        let changed: Double
    }

    private static func stamp(_ path: String) -> Stamp? {
        #if canImport(Darwin)
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return Stamp(
            modified: Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1_000_000_000,
            changed: Double(info.st_ctimespec.tv_sec) + Double(info.st_ctimespec.tv_nsec) / 1_000_000_000
        )
        #else
        return nil
        #endif
    }
}
