@testable import CompilerBackend
import Foundation
import Testing

struct MacOSPrelinkedObjectsTests {
    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func makeInputs(_ count: Int, in directory: URL) throws -> [String] {
        try (0..<count).map { index in
            let url = directory.appendingPathComponent("input-\(index).o")
            try Data("object-\(index)".utf8).write(to: url)
            return url.path
        }
    }

    private func makeDriver(in directory: URL) throws -> String {
        let driver = directory.appendingPathComponent("clang")
        try Data("driver".utf8).write(to: driver)
        return driver.path
    }

    private func makeAgedFile(_ name: String, in directory: URL, age: TimeInterval) throws {
        let url = directory.appendingPathComponent(name)
        try Data("merged".utf8).write(to: url)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: url.path
        )
    }

    private func resolveNewEntry(in cache: URL, limit: String) throws -> String {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = try #require(MacOSPrelinkedObjects.resolve(
            inputs: try makeInputs(3, in: directory), cacheDirectory: cache,
            driver: try makeDriver(in: directory), target: "arm64-apple-macosx11.0",
            environment: ["KSWIFTK_PRELINK_CACHE_LIMIT_BYTES": limit]
        ) { _, _, temporary in
            try Data("merged".utf8).write(to: temporary)
        })
        return URL(fileURLWithPath: path).lastPathComponent
    }

    @Test
    func removesOldestOwnEntriesOverTheLimitAndKeepsTheNewestTwo() throws {
        let cache = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        try makeAgedFile("prelinked-a1.o", in: cache, age: 7200)
        try makeAgedFile("prelinked-b2.o", in: cache, age: 10800)
        try makeAgedFile("prelinked-c3.o", in: cache, age: 14400)
        try makeAgedFile("prelinked-d4-00000000-0000-0000-0000-000000000000.tmp.o", in: cache, age: 14400)
        try makeAgedFile("other.o", in: cache, age: 14400)
        let nested = cache.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try makeAgedFile("prelinked-e5.o", in: nested, age: 14400)
        try FileManager.default.createSymbolicLink(
            at: cache.appendingPathComponent("prelinked-f6.o"),
            withDestinationURL: nested.appendingPathComponent("prelinked-e5.o")
        )

        let created = try resolveNewEntry(in: cache, limit: "1")

        #expect(try FileManager.default.contentsOfDirectory(atPath: cache.path).sorted()
            == [created, "nested", "other.o", "prelinked-a1.o", "prelinked-f6.o"].sorted())
        #expect(try FileManager.default.contentsOfDirectory(atPath: nested.path) == ["prelinked-e5.o"])
    }

    @Test
    func zeroLimitKeepsEveryEntry() throws {
        let cache = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        for name in ["prelinked-a1.o", "prelinked-b2.o", "prelinked-c3.o"] {
            try makeAgedFile(name, in: cache, age: 7200)
        }

        _ = try resolveNewEntry(in: cache, limit: "0")

        #expect(try FileManager.default.contentsOfDirectory(atPath: cache.path).count == 4)
    }

    @Test
    func keepsAnOldEntryThatALinkStillHolds() throws {
        let cache = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        try makeAgedFile("prelinked-a1.o", in: cache, age: 7200)
        try makeAgedFile("prelinked-b2.o", in: cache, age: 10800)
        let held = cache.appendingPathComponent("prelinked-b2.o").path
        let leases = MacOSPrelinkedObjects.Leases()
        defer { leases.release() }
        #expect(leases.hold(held))
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -10800)], ofItemAtPath: held
        )

        _ = try resolveNewEntry(in: cache, limit: "1")

        #expect(FileManager.default.fileExists(atPath: held))
    }

    @Test
    func skipsInputSetsThatCannotShrink() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let driver = try makeDriver(in: directory)
        for inputs in [[String](), ["a.o"], ["a.o", "b.o"]] {
            var builds = 0
            #expect(MacOSPrelinkedObjects.resolve(
                inputs: inputs, cacheDirectory: directory, driver: driver,
                target: "arm64-apple-macosx11.0", environment: [:],
                build: { _, _, _ in builds += 1 }
            ) == nil)
            #expect(builds == 0)
        }
    }

    @Test
    func honorsDisableEnvironmentVariable() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let inputs = try makeInputs(3, in: directory)
        var builds = 0
        #expect(MacOSPrelinkedObjects.resolve(
            inputs: inputs, cacheDirectory: directory,
            driver: try makeDriver(in: directory), target: "arm64-apple-macosx11.0",
            environment: ["KSWIFTK_NO_LINK_PRELINK": "1"],
            build: { _, _, _ in builds += 1 }
        ) == nil)
        #expect(builds == 0)
    }

    @Test
    func cachesMergedObjectAndInvalidatesOnInputChange() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let driver = try makeDriver(in: directory)
        var inputs = try makeInputs(3, in: directory)

        var builds = 0
        func resolve() -> String? {
            MacOSPrelinkedObjects.resolve(
                inputs: inputs, cacheDirectory: cache, driver: driver,
                target: "arm64-apple-macosx11.0", environment: [:]
            ) { _, _, temporary in
                builds += 1
                try Data("merged".utf8).write(to: temporary)
            }
        }

        let first = try #require(resolve())
        let second = try #require(resolve())
        #expect(first == second)
        #expect(builds == 1)
        #expect(first.hasPrefix(cache.path))
        #expect(FileManager.default.fileExists(atPath: first))

        inputs.append(directory.appendingPathComponent("missing.o").path)
        #expect(resolve() == nil)
        inputs.removeLast()

        try Data("object-0-changed".utf8)
            .write(to: URL(fileURLWithPath: inputs[0]))
        let third = try #require(resolve())
        #expect(third != first)
        #expect(builds == 2)
    }

    @Test
    func fixturePrelinksReuseOnlyTheirOwnedTemporaryCache() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = directory.appendingPathComponent("fixture root", isDirectory: true)
        let sibling = directory.appendingPathComponent("fixture root-sibling", isDirectory: true)
        let persistent = directory.appendingPathComponent("persistent", isDirectory: true)
        for root in [fixture, sibling, persistent] {
            try FileManager.default.createDirectory(
                at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        }
        let driver = try makeDriver(in: directory)
        let fixtureInputs = try makeInputs(3, in: fixture)
        let sharedInputs = try makeInputs(3, in: sibling)
        let privateCache = fixture.resolvingSymlinksInPath().appendingPathComponent("link-prelinked")
        let environment = ["KSWIFTK_TEST_ARTIFACT_TMPDIR": fixture.path]
        var builds = 0
        func resolve(
            _ inputs: [String],
            archives: [String] = [],
            environment: [String: String] = environment
        ) throws -> URL {
            let result = try #require(MacOSPrelinkedObjects.resolve(
                inputs: inputs,
                forceLoadPaths: archives,
                cacheDirectory: persistent,
                driver: driver,
                target: "arm64-apple-macosx11.0",
                environment: environment
            ) { _, _, temporary in
                builds += 1
                try Data("merged".utf8).write(to: temporary)
            })
            return URL(fileURLWithPath: result).resolvingSymlinksInPath()
        }

        // The same fresh artifact is linked by multiple test consumers.
        let first = try resolve(fixtureInputs)
        #expect(first.deletingLastPathComponent().path == privateCache.path)
        #expect(try resolve(fixtureInputs) == first)
        #expect(builds == 1)
        try Data("changed owned input".utf8).write(to: URL(fileURLWithPath: fixtureInputs[0]))
        let second = try resolve(fixtureInputs)
        #expect(second != first)
        #expect(second.deletingLastPathComponent().path == privateCache.path)
        #expect(builds == 2)
        #expect(try FileManager.default.contentsOfDirectory(atPath: persistent.path).isEmpty)

        // A matching textual prefix does not make a sibling an owned input.
        let shared = try resolve(sharedInputs)
        #expect(shared.deletingLastPathComponent().path == persistent.resolvingSymlinksInPath().path)
        #expect(try resolve(sharedInputs, environment: [:]) == shared)

        // Only canonical containment is relevant, including aliases and
        // force-loaded archives. No writes to an unrelated input directory.
        let outsideAlias = directory.appendingPathComponent("owned-alias.o")
        try FileManager.default.createSymbolicLink(
            at: outsideAlias, withDestinationURL: URL(fileURLWithPath: fixtureInputs[0])
        )
        let viaAlias = try resolve([outsideAlias.path] + Array(sharedInputs.dropFirst()))
        #expect(viaAlias.deletingLastPathComponent().path == privateCache.path)
        let insideAlias = fixture.appendingPathComponent("shared-alias.o")
        try FileManager.default.createSymbolicLink(
            at: insideAlias, withDestinationURL: URL(fileURLWithPath: sharedInputs[0])
        )
        let external = try resolve([insideAlias.path] + Array(sharedInputs.dropFirst()))
        #expect(external.deletingLastPathComponent().path == persistent.resolvingSymlinksInPath().path)
        let forceLoaded = try resolve(sharedInputs, archives: [fixtureInputs[1]])
        #expect(forceLoaded.deletingLastPathComponent().path == privateCache.path)

        // The ordinary persistent cache still applies when the opt-in root
        // does not meet the runner's owned scratch-directory contract.
        let aliasRoot = directory.appendingPathComponent("root-alias")
        try FileManager.default.createSymbolicLink(at: aliasRoot, withDestinationURL: fixture)
        let defaultForFixture = try resolve(fixtureInputs, environment: [:])
        #expect(try resolve(fixtureInputs, environment: ["KSWIFTK_TEST_ARTIFACT_TMPDIR": aliasRoot.path]) == defaultForFixture)
        #expect(try resolve(fixtureInputs, environment: ["KSWIFTK_TEST_ARTIFACT_TMPDIR": directory.path + "/./fixture root"]) == defaultForFixture)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fixture.path)
        #expect(try resolve(fixtureInputs) == defaultForFixture)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fixture.path)

        let aliasFixture = directory.appendingPathComponent("another fixture", isDirectory: true)
        try FileManager.default.createDirectory(
            at: aliasFixture, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.createSymbolicLink(
            at: aliasFixture.appendingPathComponent("link-prelinked"), withDestinationURL: sibling
        )
        let aliasInputs = try makeInputs(3, in: aliasFixture)
        let withChildAlias = try resolve(aliasInputs, environment: ["KSWIFTK_TEST_ARTIFACT_TMPDIR": aliasFixture.path])
        #expect(withChildAlias.deletingLastPathComponent().path == persistent.resolvingSymlinksInPath().path)
        #expect(try FileManager.default.contentsOfDirectory(atPath: sibling.path).allSatisfy { $0.hasPrefix("input-") })

        // The suite owner, not the compiler, removes its directory after
        // children have completed. The ordinary cache remains reusable.
        try FileManager.default.removeItem(at: fixture)
        #expect(!FileManager.default.fileExists(atPath: first.path))
        #expect(!FileManager.default.fileExists(atPath: second.path))
        #expect(FileManager.default.fileExists(atPath: shared.path))
        #expect(try resolve(sharedInputs) == shared)
    }

    @Test
    func fallsBackWhenPartialLinkFails() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let inputs = try makeInputs(3, in: directory)
        struct BuildFailure: Error {}
        #expect(MacOSPrelinkedObjects.resolve(
            inputs: inputs, cacheDirectory: cache,
            driver: try makeDriver(in: directory), target: "arm64-apple-macosx11.0",
            environment: [:],
            build: { _, _, _ in throw BuildFailure() }
        ) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: cache.path).isEmpty)
    }

    @Test
    func rejectsUntrustedCacheDirectory() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: cache.path)
        let inputs = try makeInputs(3, in: directory)
        var builds = 0
        #expect(MacOSPrelinkedObjects.resolve(
            inputs: inputs, cacheDirectory: cache,
            driver: try makeDriver(in: directory), target: "arm64-apple-macosx11.0",
            environment: [:],
            build: { _, _, _ in builds += 1 }
        ) == nil)
        #expect(builds == 0)
    }

    @Test
    func cachedObjectIsOwnerOnly() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let inputs = try makeInputs(3, in: directory)
        let resolved = try #require(MacOSPrelinkedObjects.resolve(
            inputs: inputs, cacheDirectory: cache,
            driver: try makeDriver(in: directory), target: "arm64-apple-macosx11.0",
            environment: [:]
        ) { _, _, temporary in
            try Data("merged".utf8).write(to: temporary)
        })
        let attributes = try FileManager.default.attributesOfItem(atPath: resolved)
        #expect((attributes[.posixPermissions] as? NSNumber)?.uint16Value == 0o600)
    }

    @Test
    func mergesForceLoadedArchivesAndKeysOnTheirContent() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let driver = try makeDriver(in: directory)
        let inputs = try makeInputs(3, in: directory)
        let archive = directory.appendingPathComponent("compatibility.a")
        try Data("archive".utf8).write(to: archive)

        var builds = 0
        var receivedArchives: [String] = []
        func resolve() -> String? {
            MacOSPrelinkedObjects.resolve(
                inputs: inputs, forceLoadPaths: [archive.path], cacheDirectory: cache,
                driver: driver, target: "arm64-apple-macosx11.0", environment: [:]
            ) { _, archives, temporary in
                builds += 1
                receivedArchives = archives
                try Data("merged".utf8).write(to: temporary)
            }
        }

        let first = try #require(resolve())
        #expect(receivedArchives == [archive.path])
        #expect(resolve() == first)
        #expect(builds == 1)

        try Data("archive-changed".utf8).write(to: archive)
        let second = try #require(resolve())
        #expect(second != first)
        #expect(builds == 2)
    }

    @Test
    func fallsBackWhenAForceLoadedArchiveIsMissing() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let inputs = try makeInputs(3, in: directory)
        var builds = 0
        #expect(MacOSPrelinkedObjects.resolve(
            inputs: inputs,
            forceLoadPaths: [directory.appendingPathComponent("missing.a").path],
            cacheDirectory: cache, driver: try makeDriver(in: directory),
            target: "arm64-apple-macosx11.0", environment: [:],
            build: { _, _, _ in builds += 1 }
        ) == nil)
        #expect(builds == 0)
    }
}
