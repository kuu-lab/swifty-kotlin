#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension DiagnosticEngineTests {
    @Test
    func leanDiagnosticOrderPreservesStringComparisonAndStableRendering() throws {
        let sources = SourceManager()
        let first = sources.addFile(path: "z.kt", contents: Data("first\n".utf8))
        let second = sources.addFile(path: "a.kt", contents: Data("second\n".utf8))

        func diagnostic(
            _ id: String, _ severity: DiagnosticSeverity, _ code: String, _ message: String,
            file: FileID? = nil, offset: Int = 0
        ) -> Diagnostic {
            let range = file.map {
                let location = SourceLocation(file: $0, offset: offset)
                return SourceRange(start: location, end: location)
            }
            return Diagnostic(
                severity: severity, code: code, message: message, primaryRange: range,
                secondaryRanges: [], codeActions: [DiagnosticCodeAction(title: id)]
            )
        }

        let input = [
            diagnostic("unlocated", .error, "", ""),
            diagnostic("later-file", .error, "", "", file: second),
            diagnostic("later-offset", .error, "", "", file: first, offset: 1),
            diagnostic("info", .info, "", "", file: first),
            diagnostic("note", .note, "", "", file: first),
            diagnostic("warning", .warning, "", "", file: first),
            diagnostic("first-tie", .error, "e\u{301}", "é", file: first),
            diagnostic("code", .error, "z", "é", file: first),
            diagnostic("message", .error, "é", "z", file: first),
            diagnostic("second-tie", .error, "é", "e\u{301}", file: first),
        ]
        let expected = [7, 8, 6, 9, 5, 4, 3, 2, 1, 0].map { input[$0] }
        #expect(LeanParser.orderDiagnostics(input) == expected)

        let engine = DiagnosticEngine()
        input.forEach(engine.emit)
        let expectedText = expected.map { diagnostic in
            let single = DiagnosticEngine()
            single.emit(diagnostic)
            return single.render(sources)
        }.joined(separator: "\n")
        #expect(engine.render(sources).utf8.elementsEqual(expectedText.utf8))
        let json = try #require(
            JSONSerialization.jsonObject(with: Data(engine.renderJSON(sources).utf8)) as? [String: Any]
        )
        let entries = try #require(json["diagnostics"] as? [[String: Any]])
        let ids = entries.compactMap { ($0["codeActions"] as? [[String: Any]])?.first?["title"] as? String }
        #expect(ids == expected.map { $0.codeActions[0].title })
        #expect(engine.diagnostics == input)

        engine.sortBySourceLocation()
        #expect(engine.diagnostics == expected)
        engine.sortBySourceLocation()
        #expect(engine.diagnostics == expected)
    }

    @Test
    func leanDiagnosticOrderPreservesSignedCoordinates() {
        let locations: [CompilerCore.SourceLocation?] = [
            SourceLocation(file: FileID(rawValue: Int32.max), offset: Int.min),
            nil,
            SourceLocation(file: FileID(rawValue: Int32.min), offset: Int.max),
            SourceLocation(file: FileID(rawValue: Int32.min), offset: 0),
            SourceLocation(file: FileID(rawValue: Int32.min), offset: Int.min),
        ]
        let input = locations.map { location in
            Diagnostic(
                severity: .error, code: "", message: "",
                primaryRange: location.map { SourceRange(start: $0, end: $0) }, secondaryRanges: []
            )
        }
        #expect(LeanParser.orderDiagnostics(input) == [input[4], input[3], input[2], input[0], input[1]])
    }
}
#endif
