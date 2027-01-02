@testable import CompilerBackend
import CompilerCore
import Foundation
import Testing

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@Suite
struct LinkPhaseManifestLoadingTests {
    @Test(arguments: [false, true])
    func manifestLoadingPreservesContainedSelectionAndFallback(macOSPrelinkProbe: Bool) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let library = root.appendingPathComponent("fixture.kklib", isDirectory: true)
        let objects = library.appendingPathComponent("objects", isDirectory: true)
        try fm.createDirectory(at: objects, withIntermediateDirectories: true)
        let fallbackA = objects.appendingPathComponent("a.o")
        let fallbackB = objects.appendingPathComponent("b.o")
        // Create in reverse order to exercise the sorted directory fallback.
        try Data([2]).write(to: fallbackB)
        try Data([1]).write(to: fallbackA)
        let chosen = library.appendingPathComponent("selected.o")
        try Data([3]).write(to: chosen)
        let outside = root.appendingPathComponent("outside.o")
        try Data([4]).write(to: outside)
        let manifest = library.appendingPathComponent("manifest.json")
        let internalManifest = library.appendingPathComponent("nested/inside.json")
        try fm.createDirectory(at: internalManifest.deletingLastPathComponent(), withIntermediateDirectories: true)
        let externalManifest = root.appendingPathComponent("outside.json")
        let bytes = Data(#"{"formatVersion":2,"moduleName":"Fixture","objects":["selected.o","../outside.o","objects/a.o","selected.o"]}"#.utf8)
        try bytes.write(to: internalManifest)
        try bytes.write(to: externalManifest)

        let phase = LinkPhase()
        // A macOS target visits the prelinked-candidate probe as well as the
        // object path selection. The fixture is not stdlib and never invokes
        // toolchain/runtime fingerprint work.
        let target: TargetTriple? = macOSPrelinkProbe
            ? TargetTriple(arch: "arm64", vendor: "apple", os: "macosx", osVersion: nil)
            : nil
        let fallback = [fallbackA, fallbackB].map { $0.resolvingSymlinksInPath().standardizedFileURL.path }
        let selected = [chosen, fallbackA].map { $0.resolvingSymlinksInPath().standardizedFileURL.path }
        func check(_ expected: [String]) throws {
            let result = try phase.discoverLibraryLinkInputs(searchPaths: [library.path], target: target)
            #expect(result.objects == expected)
            #expect(!result.includesRuntime)
        }

        try check(fallback) // absent manifest
        try Data([0xff]).write(to: manifest)
        try check(fallback) // malformed JSON
        try fm.removeItem(at: manifest)
        try fm.createDirectory(at: manifest, withIntermediateDirectories: false)
        try check(fallback) // non-regular manifest
        try fm.removeItem(at: manifest)
        try #require(mkfifo(manifest.path, S_IRUSR | S_IWUSR) == 0)
        try check(fallback)
        try fm.removeItem(at: manifest)
        try fm.createSymbolicLink(at: manifest, withDestinationURL: externalManifest)
        try check(fallback) // escaped manifest cannot select the otherwise valid object
        try fm.removeItem(at: manifest)
        try fm.createSymbolicLink(at: manifest, withDestinationURL: internalManifest)
        try check(selected) // valid contained symlink, duplicate/escaping object filtered
        try fm.removeItem(at: manifest)
        try bytes.write(to: manifest)
        try check(selected) // ordinary valid manifest
    }

    @Test
    func manifestBudgetIsInclusiveAndRejectsOversizedCandidatesBeforeFallback() throws {
        let fm = FileManager.default
        let library = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib", isDirectory: true)
        defer { try? fm.removeItem(at: library) }
        try fm.createDirectory(at: library.appendingPathComponent("objects"), withIntermediateDirectories: true)
        let selected = library.appendingPathComponent("selected.o")
        try Data([1]).write(to: selected)
        try Data([2]).write(to: library.appendingPathComponent("objects/fallback.o"))
        let manifest = library.appendingPathComponent("manifest.json")
        let limit = LinkLibraryManifest.maximumBytes
        var bytes = Data(#"{"formatVersion":2,"moduleName":"Fixture","objects":["selected.o"]}"#.utf8)
        bytes.append(Data(repeating: 0x20, count: limit - bytes.count))
        try bytes.write(to: manifest)

        let phase = LinkPhase()
        let paths = [library.path]
        let exact = try phase.discoverLibraryLinkInputs(searchPaths: paths, target: nil)
        #expect(exact.objects == [selected.resolvingSymlinksInPath().standardizedFileURL.path])
        #expect(!exact.includesRuntime)

        let handle = try FileHandle(forWritingTo: manifest)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0x20]))
        try handle.close()
        #expect(throws: CompilerPipelineError.self) {
            try phase.discoverLibraryObjects(searchPaths: paths)
        }

        let prelinked = #"{"libraryKind":"stdlib","prelinkedObjectIncludesRuntime":true,"prelinkedObject":"selected.o"}"#
        try Data(prelinked.utf8).write(to: manifest)
        let sparse = try FileHandle(forWritingTo: manifest)
        try sparse.truncate(atOffset: UInt64(limit) * 8)
        try sparse.close()
        let target = TargetTriple(arch: "arm64", vendor: "apple", os: "macosx", osVersion: nil)
        #expect(throws: CompilerPipelineError.self) {
            try phase.discoverLibraryLinkInputs(searchPaths: paths, target: target)
        }
    }

    enum ManifestChange: CaseIterable {
        case replacement, growth, fifo
    }

    @Test(arguments: ManifestChange.allCases)
    func changedManifestFailsClosed(change: ManifestChange) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let manifest = root.appendingPathComponent("manifest.json")
        let bytes = Data(#"{"objects":["a.o"]}"#.utf8)
        try bytes.write(to: manifest)
        #expect(throws: CompilerPipelineError.self) {
            try LinkLibraryManifest.load(in: root.resolvingSymlinksInPath().standardizedFileURL) { descriptor, limit in
                switch change {
                case .replacement:
                    try Data(#"{"objects":["b.o"]}"#.utf8).write(to: manifest, options: .atomic)
                case .fifo:
                    try fm.removeItem(at: manifest)
                    try #require(mkfifo(manifest.path, S_IRUSR | S_IWUSR) == 0)
                case .growth:
                    break
                }
                let result = StdlibArtifactCache.readManifest(descriptor: descriptor, limit: limit)
                #expect(result == .data(bytes))
                if change == .growth {
                    let handle = try FileHandle(forWritingTo: manifest)
                    try handle.truncate(atOffset: UInt64(limit) + 1)
                    try handle.close()
                }
                return result
            }
        }
    }
}
