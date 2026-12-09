@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypedAnnotationMetadataTests {
    @Test
    func annotationTypeArgumentRangesPreserveTopLevelCommaSemantics() throws {
        let fixtures: [(source: String, arguments: [String])] = [
            ("", []),
            (",", [""]),
            (",Int,,String,", ["", "Int", "", "String"]),
            ("Pair<List<Int>,String>,Boolean", ["Pair<List<Int>,String>", "Boolean"]),
            ("(Int,String)->Int,Boolean", ["(Int,String)->Int", "Boolean"]),
            ("(a < b,c),Int", ["(a < b,c)", "Int"]),
            ("Box<(a > b,c),String>,Int", ["Box<(a > b,c),String>", "Int"]),
            ("[a < b,c],Int", ["[a < b,c]", "Int"]),
            ("{ a < b,c },Int", ["{ a < b,c }", "Int"]),
            (#""${a < b,c}",Int"#, [#""${a < b,c}""#, "Int"]),
            (")]}>,Int", [")]}>", "Int"]),
            ("(Int,String", ["(Int,String"]),
        ]

        for fixture in fixtures {
            let source = "prefix " + fixture.source
            let lexed = lex(source)
            let tokens = lexed.tokens.dropFirst().dropLast()
            let ranges = try #require(LeanParser.annotationTypeArgumentRanges(tokens, diagnostics: lexed.diagnostics))
            let arguments = ranges.map { range in
                guard let first = tokens[range].first, let last = tokens[range].last else { return "" }
                let offsets = first.range.start.offset..<last.range.end.offset
                let bytes = source.utf8.dropFirst(offsets.lowerBound).prefix(offsets.count)
                return String(decoding: bytes, as: UTF8.self)
            }
            #expect(arguments == fixture.arguments, Comment(rawValue: fixture.source))
            #expect(lexed.diagnostics.diagnostics.isEmpty, Comment(rawValue: fixture.source))
        }
    }

    @Test
    func typePositionAnnotationTypeArgumentsAreValidatedWithNestedCommasAndProjections() throws {
        _ = try semaContext(from: """
        annotation class Pair<T, U>
        fun split(x: @Pair<Pair<Int, String>, (Int, String) -> Int,> Int): Int = x
        fun projections(x: @Pair<*, out String> Int): Int = x
        """, includeStdlib: false)
    }
}
