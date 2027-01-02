import Foundation
@testable import KSwiftKCLI
import Testing

@Suite("CLI.DuplicateInput")
struct CLIDuplicateInputTests {
    private func withSources(_ body: (String) throws -> Void) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        try fm.createDirectory(atPath: root + "/sub", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: root + "/other/inner", withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: root) }
        try Data("fun f(): Int = 1\nfun main() { f() }\n".utf8).write(to: URL(fileURLWithPath: root + "/B.kt"))
        try Data("fun g(): Int = 2\n".utf8).write(to: URL(fileURLWithPath: root + "/other/B.kt"))
        try fm.createSymbolicLink(atPath: root + "/link.kt", withDestinationPath: root + "/B.kt")
        try fm.createSymbolicLink(atPath: root + "/dirlink", withDestinationPath: root)
        try fm.createSymbolicLink(atPath: root + "/jump", withDestinationPath: root + "/other/inner")
        try fm.linkItem(atPath: root + "/B.kt", toPath: root + "/hard.kt")
        try body(root)
    }

    @Test(arguments: ["/B.kt", "/./B.kt", "//B.kt", "/sub/../B.kt"])
    func secondSpellingOfTheSameFileIsDropped(spelling: String) throws {
        try withSources { root in
            let options = try CLIParser.parse(args: [root + "/B.kt", root + spelling])
            #expect(options.inputs == [root + "/B.kt"])
        }
    }

    @Test
    func relativeAndAbsoluteSpellingsAreOneInput() throws {
        let absolute = FileManager.default.currentDirectoryPath + "/main.kt"
        let options = try CLIParser.parse(args: ["main.kt", absolute, "./main.kt"])
        #expect(options.inputs == ["main.kt"])
    }

    @Test
    func relativeSpellingIsComparedByTheFileThatIsLoaded() throws {
        try withSources { root in
            let depth = FileManager.default.currentDirectoryPath.split(separator: "/").count
            let relative = String(repeating: "../", count: depth) + String(root.dropFirst()) + "/jump/../B.kt"
            let options = try CLIParser.parse(args: [root + "/B.kt", relative])
            #expect(options.inputs == [root + "/B.kt"])
        }
    }

    @Test
    func firstSpellingAndOrderAreKept() throws {
        try withSources { root in
            let options = try CLIParser.parse(args: [
                root + "/./B.kt", root + "/other/B.kt", root + "/B.kt",
            ])
            #expect(options.inputs == [root + "/./B.kt", root + "/other/B.kt"])
        }
    }

    @Test(arguments: ["/link.kt", "/dirlink/B.kt", "/hard.kt", "/jump/../B.kt", "/other/B.kt"])
    func distinctFilesAndLinksAreKept(second: String) throws {
        try withSources { root in
            let options = try CLIParser.parse(args: [root + "/B.kt", root + second])
            #expect(options.inputs == [root + "/B.kt", root + second])
        }
    }

    @Test
    func repeatedJavaSourceIsDropped() throws {
        let options = try CLIParser.parse(args: ["--emit", "apk", "Main.kt", "A.java", "./A.java"])
        #expect(options.android.javaSources == ["A.java"])
    }

    @Test
    func compilingTwoSpellingsOfOneFileSucceeds() throws {
        try withSources { root in
            let exitCode = CLIApplication.runCompilation(args: [
                "--no-stdlib", "--emit", "kir", "--no-incremental", "-o", root + "/out.kir",
                root + "/B.kt", root + "/./B.kt",
            ])
            #expect(exitCode == 0)
        }
    }
}

@Suite("CLI.WatchDuplicateInput")
struct CLIWatchDuplicateInputTests {
    @Test
    func repeatedWatchedPathYieldsOneSignature() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).kt")
        try Data("fun main() {}\n".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let single = CLIWatchMode.fileSignatures(paths: [file.path])
        let repeated = CLIWatchMode.fileSignatures(paths: [file.path, file.path])

        #expect(single.count == 1)
        #expect(repeated == single)
    }
}
