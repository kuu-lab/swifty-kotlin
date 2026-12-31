@testable import CompilerTestSupport
import Foundation
import Testing

struct TemporaryFileResultTests {
    @Test func returnsValuesAfterRemovingFiles() throws {
        let single = try withTemporaryFile(contents: "first", fileExtension: "txt") { path in
            #expect(path.hasSuffix(".txt"))
            return (path, try String(contentsOfFile: path, encoding: .utf8))
        }
        #expect(single.1 == "first")
        #expect(!FileManager.default.fileExists(atPath: single.0))

        let paths = try withTemporaryFiles(contents: ["a", "b"]) { paths in
            let values = try paths.map { try String(contentsOfFile: $0, encoding: .utf8) }
            #expect(values == ["a", "b"])
            return paths
        }
        #expect(paths.allSatisfy { !FileManager.default.fileExists(atPath: $0) })
    }

    @Test func propagatesBodyErrorAfterCleanup() throws {
        struct Failure: Error { let path: String }
        do {
            let _: Int = try withTemporaryFile(contents: "") { throw Failure(path: $0) }
            Issue.record("Expected the body to throw")
        } catch let error as Failure {
            #expect(!FileManager.default.fileExists(atPath: error.path))
        }
    }
}
