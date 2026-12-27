@testable import CompilerBackend
import CompilerCore
import Foundation
import Testing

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
        let internalManifest = library.appendingPathComponent("inside.json")
        let externalManifest = root.appendingPathComponent("outside.json")
        let bytes = Data(#"{"formatVersion":1,"moduleName":"Fixture","objects":["selected.o","../outside.o","selected.o"]}"#.utf8)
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
        let selected = [chosen.resolvingSymlinksInPath().standardizedFileURL.path]
        func check(_ expected: [String]) {
            let result = phase.discoverLibraryLinkInputs(searchPaths: [library.path], target: target)
            #expect(result.objects == expected)
            #expect(!result.includesRuntime)
        }

        check(fallback) // absent manifest
        try Data([0xff]).write(to: manifest)
        check(fallback) // malformed JSON
        try fm.removeItem(at: manifest)
        try fm.createDirectory(at: manifest, withIntermediateDirectories: false)
        check(fallback) // non-regular manifest
        try fm.removeItem(at: manifest)
        try fm.createSymbolicLink(at: manifest, withDestinationURL: externalManifest)
        check(fallback) // escaped manifest cannot select the otherwise valid object
        try fm.removeItem(at: manifest)
        try fm.createSymbolicLink(at: manifest, withDestinationURL: internalManifest)
        check(selected) // valid contained symlink, duplicate/escaping object filtered
        try fm.removeItem(at: manifest)
        try bytes.write(to: manifest)
        check(selected) // ordinary valid manifest
    }
}
