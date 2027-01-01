@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct DoWhileSeparatorTests {
    @Test(arguments: [
        ("do |; while (n++ < 3)", ";"),
        ("do while (n++ < 3) |while (n++ < 5)", "while"),
        ("outer@ do /* body */ |; while (n++ < 3)", ";"),
        ("outer@ do while (n++ < 3) /* gap */ |while (n++ < 5)", "while"),
        ("run { do |; while (n++ < 3) }", ";"),
        ("run { do while (n++ < 3) |while (n++ < 5) }", "while"),
    ])
    func invalidEmptyLoopStopsAtTheUnexpectedToken(body: String, token: String) throws {
        var source = "fun demo() { var n = 0; \(body); println(n) }"
        let marker = try #require(source.firstIndex(of: "|"))
        let offset = source[..<marker].utf8.count
        source.remove(at: marker)
        let (_, ctx) = try buildASTModule(from: source, includeStdlib: false)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        try #require(errors.count == 1)
        let error = try #require(errors.first)
        #expect(error.code == "KSWIFTK-PARSE-0004")
        let range = try #require(error.primaryRange)
        #expect(range.start.offset == offset)
        #expect(range.end.offset == offset + token.utf8.count)
    }

    @Test(arguments: [
        "do {} while (n++ < 3); while (n++ < 5) {}",
        "do { ; } while (n++ < 3)",
        "do /* body */ while (n++ < 3); while (n++ < 5) {}",
        "outer@ do while (n++ < 3)\nwhile (n++ < 5) {}",
        "run { do while (n++ < 3); while (n++ < 5) {} }",
        "do { do while (n++ < 3) } while (n++ < 5)",
        "do do while (n++ < 1) while (n++ < 3)",
        "do while (n++ < 3) // next loop\n while (n++ < 5) {}",
    ])
    func keepsSeparatedLoopsAndBracedBodies(_ body: String) throws {
        let (_, ctx) = try buildASTModule(from: "fun demo() { var n = 0; \(body) }", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
