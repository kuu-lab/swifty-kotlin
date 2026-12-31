import Foundation
@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimeTempCreationTests {
    @Test func tempCreationRejectsInvalidFragmentsAndUsesPrivateModes() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let rootRaw = __kk_file_new(runtimeMakeUTF8StringRaw(root.path))
        var thrown = 0
        let creators: [(Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int] = [
            __kk_io_createTempFile, __kk_io_createTempDir,
        ]
        for create in creators {
            for (prefix, suffix) in [
                ("../escape", ".tmp"), ("tmp", "/../../x"), ("..", ".tmp"),
                ("tmp", ".."), ("bad\\name", ".tmp"), ("tmp", "\0bad"),
            ] {
                let raw = create(runtimeMakeUTF8StringRaw(prefix), runtimeMakeUTF8StringRaw(suffix), rootRaw, &thrown)
                #expect(raw == runtimeNullSentinelInt)
                #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "kotlin.IllegalArgumentException")
            }
        }
        #expect(try fm.contentsOfDirectory(atPath: root.path).isEmpty)

        for (index, create) in creators.enumerated() {
            let raw = create(runtimeMakeUTF8StringRaw("valid..name"), runtimeMakeUTF8StringRaw(".tmp"), rootRaw, &thrown)
            #expect(thrown == 0)
            let pointer = try #require(UnsafeMutableRawPointer(bitPattern: raw))
            let file = try #require(tryCast(pointer, to: RuntimeFileBox.self))
            #expect(file.path.hasPrefix(root.path + "/valid..name"))
            #expect(file.path.hasSuffix(".tmp"))
            let attrs = try fm.attributesOfItem(atPath: file.path)
            let mode = try #require(attrs[.posixPermissions] as? NSNumber).intValue & 0o777
            let allowed = index == 0 ? 0o600 : 0o700
            // Respect the invoking process's umask, even if it removes owner bits.
            #expect(mode & ~allowed == 0)
            #expect(attrs[.type] as? FileAttributeType == (index == 0 ? .typeRegular : .typeDirectory))
        }
    }

    @Test(arguments: [false, true])
    func deprecatedTempOverloadsSelectDefaultsAndEntryKind(directory: Bool) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let rawRoot = __kk_file_new(runtimeMakeUTF8StringRaw(root.path))
        let prefix = runtimeMakeUTF8StringRaw("fixture")
        let suffix = runtimeMakeUTF8StringRaw(".suffix")
        var thrown = -1
        for variant in 0..<4 {
            let raw: Int
            if directory {
                switch variant {
                case 0: raw = __kk_io_createTempDir_default(&thrown)
                case 1: raw = __kk_io_createTempDir_prefix(prefix, &thrown)
                case 2: raw = __kk_io_createTempDir_prefix_suffix(prefix, suffix, &thrown)
                default: raw = __kk_io_createTempDir(prefix, suffix, rawRoot, &thrown)
                }
            } else {
                switch variant {
                case 0: raw = __kk_io_createTempFile_default(&thrown)
                case 1: raw = __kk_io_createTempFile_prefix(prefix, &thrown)
                case 2: raw = __kk_io_createTempFile_prefix_suffix(prefix, suffix, &thrown)
                default: raw = __kk_io_createTempFile(prefix, suffix, rawRoot, &thrown)
                }
            }
            #expect(thrown == 0)
            let file = try #require(resolveRuntimeHandle(raw, as: RuntimeFileBox.self))
            defer { try? fm.removeItem(atPath: file.path) }
            let url = URL(fileURLWithPath: file.path)
            let expectedRoot = variant == 3 ? root : URL(fileURLWithPath: NSTemporaryDirectory())
            #expect(url.deletingLastPathComponent().resolvingSymlinksInPath().path
                == expectedRoot.resolvingSymlinksInPath().path)
            #expect(url.lastPathComponent.hasPrefix(variant == 0 ? "tmp" : "fixture"))
            #expect(url.lastPathComponent.hasSuffix(variant < 2 ? ".tmp" : ".suffix"))
            let attrs = try fm.attributesOfItem(atPath: file.path)
            #expect(attrs[.type] as? FileAttributeType == (directory ? .typeDirectory : .typeRegular))
        }
    }

    @Test func exclusiveTempCreationDoesNotFollowCollisionSymlinks() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let target = root.appendingPathComponent("target")
        let original = Data([1, 2, 3])
        try original.write(to: target)
        let collision = try #require(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        let link = root.appendingPathComponent("tmp" + collision.uuidString + ".tmp")
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        for isDirectory in [false, true] {
            var attempts = 0
            #expect(throws: RuntimeThrownHandle.self) {
                try runtimeCreateExclusiveTempPath(
                    rootDirectory: root.path, prefix: "tmp", suffix: ".tmp",
                    isDirectory: isDirectory,
                    makeUUID: { attempts += 1; return collision }
                )
            }
            #expect(attempts == 10)
            #expect(try Data(contentsOf: target) == original)
            #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == target.path)

            let fresh = UUID()
            attempts = 0
            let created = try runtimeCreateExclusiveTempPath(
                rootDirectory: root.path, prefix: "tmp", suffix: ".tmp",
                isDirectory: isDirectory,
                makeUUID: { attempts += 1; return attempts == 1 ? collision : fresh }
            )
            #expect(attempts == 2)
            #expect(created == root.appendingPathComponent("tmp" + fresh.uuidString + ".tmp").path)
            #expect(try Data(contentsOf: target) == original)
        }
    }
}
