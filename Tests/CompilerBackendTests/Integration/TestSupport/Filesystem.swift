@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation

func diffCaseSource(_ name: String, file: StaticString = #filePath) throws -> String {
    try CompilerTestSupport.diffCaseSource(name, file: file)
}

func fixtureOrDiffCaseSource(_ fixtures: URL, _ name: String, file: StaticString = #filePath) throws -> String {
    let local = fixtures.appendingPathComponent(name + ".kt")
    guard FileManager.default.fileExists(atPath: local.path) else {
        return try diffCaseSource(name + ".kt", file: file)
    }
    return try String(contentsOf: local, encoding: .utf8)
}

func withKklibFixture(
    moduleName: String,
    records: [MetadataRecord],
    recordBodies: [Data]? = nil,
    body: (String) throws -> Void
) throws {
    let fm = FileManager.default
    let libDir = fm.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
        .appendingPathExtension("kklib")
    defer { try? fm.removeItem(at: libDir) }
    try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
    let manifest = """
    {
      "formatVersion": 2,
      "sourceVarargStorageABI": "array-v1",
      "moduleName": "\(moduleName)",
      "metadata": "metadata.bin"
    }
    """
    try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
    let encoder = MetadataEncoder()
    let metadata = if let recordBodies {
        encoder.serializeCompactIndexedFixture(records, recordBodies: recordBodies)
    } else {
        encoder.serializeCompactIndexed(records)
    }
    try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
    try body(libDir.path)
}
