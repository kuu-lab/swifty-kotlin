#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct LeanParserResourceSelectionTests {
    private func makeBundle(
        in root: URL,
        name: String,
        buildID: String?,
        modifiedAt: Date? = nil
    ) throws -> Bundle {
        let bundleURL = root.appendingPathComponent("\(name).bundle", isDirectory: true)
        let resourcesURL = bundleURL.appendingPathComponent("LeanParserResources", isDirectory: true)
        try FileManager.default.createDirectory(at: resourcesURL, withIntermediateDirectories: true)
        if let buildID {
            let buildIDURL = resourcesURL.appendingPathComponent(".build-id")
            try buildID.write(to: buildIDURL, atomically: true, encoding: .utf8)
            if let modifiedAt {
                try FileManager.default.setAttributes(
                    [.modificationDate: modifiedAt],
                    ofItemAtPath: buildIDURL.path
                )
            }
        }
        return try #require(Bundle(url: bundleURL))
    }

    @Test
    func prefersNewestBuildIDAndSkipsInvalidBundles() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("lean-parser-resource-selection-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let older = try makeBundle(
            in: root,
            name: "Older",
            buildID: "aaa111\n",
            modifiedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let newer = try makeBundle(
            in: root,
            name: "Newer",
            buildID: "bbb222\n",
            modifiedAt: Date(timeIntervalSince1970: 1_700_000_100)
        )
        let emptyStamp = try makeBundle(in: root, name: "Empty", buildID: "   \n")
        let missingStamp = try makeBundle(in: root, name: "Missing", buildID: nil)

        let selected = LeanParser.resourceDirectories(
            from: [older, missingStamp, emptyStamp, newer, newer]
        )

        #expect(selected.count == 2)
        #expect(selected[0].standardizedFileURL == newer.resourceURL?.appendingPathComponent("LeanParserResources").standardizedFileURL)
        #expect(selected[1].standardizedFileURL == older.resourceURL?.appendingPathComponent("LeanParserResources").standardizedFileURL)
    }

    @Test
    func loadsBundledLeanParserUsingRuntimeBuildID() {
        #expect(LeanParser.bindings != nil)
    }
}
#endif
