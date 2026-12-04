@testable import CompilerCore
import Testing

extension AnnotationRetentionMetadataTests {
    @Test(arguments: [
        ("value = ((\u{200B}AnnotationRetention.SOURCE\u{00A0}))", AnnotationRetentionKind.source),
        ("\r\n ((.kotlin..annotation.AnnotationRetention.BINARY.))\t", .binary),
        ("value = ((RUNTIME))", .runtime),
        ("((UNKNOWN))", .runtime),
        ("(BINARY)(SOURCE)", .runtime),
        ("((BINARY)", .runtime),
        ("((BINARY)))", .runtime),
        ("AnnotationRetention . BINARY", .runtime),
        ("=key= ((BINARY))", .binary),
        ("SOURCE=", .source),
        ("key==BINARY", .runtime),
        ("x=\u{0301}BINARY", .runtime),
        ("prefix.\u{0301}BINARY", .runtime),
        ("", .runtime),
    ])
    func classifiesLegacyRetentionSpellings(argument: String, expected: AnnotationRetentionKind) {
        #expect(LeanParser.annotationRetentionKind(argument) == expected)
    }

    @Test
    func canonicalizesOnlyMatchingRetentionEntryImports() {
        let interner = StringInterner()
        let fileID = FileID(rawValue: 0)
        let location = SourceLocation(file: fileID, offset: 0)
        let range = SourceRange(start: location, end: location)
        func entryImport(_ path: [String], as alias: String? = nil) -> ImportDecl {
            ImportDecl(range: range, path: path.map(interner.intern), alias: alias.map(interner.intern))
        }
        let enumPath = ["kotlin", "annotation", "AnnotationRetention"]
        let file = ASTFile(
            fileID: fileID, packageFQName: [],
            imports: [
                entryImport(["somewhere", "elsewhere", "OtherRetention", "RUNTIME"], as: "Bin"),
                entryImport(["kotlin", "annotation.AnnotationRetention", "RUNTIME"], as: "Bin"),
                entryImport(enumPath + ["BINARY"], as: "Bin"),
                entryImport(enumPath + ["SOURCE"], as: "Bin"),
                entryImport(enumPath + ["SOURCE"], as: "Café"),
                entryImport(enumPath + ["BINARY"], as: "RUNTIME"),
                entryImport(enumPath + ["UNKNOWN"], as: "Bad"),
                entryImport(enumPath + ["SOURCE"], as: "Bad"),
                entryImport(enumPath + ["SOURCE"]),
                entryImport(enumPath + ["RUNTIME"], as: "Live"),
            ],
            topLevelDecls: [], scriptBody: []
        )
        let binary = "kotlin.annotation.AnnotationRetention.BINARY"
        let source = "kotlin.annotation.AnnotationRetention.SOURCE"
        let runtime = "kotlin.annotation.AnnotationRetention.RUNTIME"
        let spellings = [
            " va\u{0301}lue  =\u{2003}((\tBin\u{00A0}))\r\n",
            "((Cafe\u{0301}))",
            "((AnnotationRetention.RUNTIME))",
            "source=((SOURCE))",
            "((Bad))",
            "value=((Live))",
            "=(Bin)",
            "Bin=",
            "(Bin)(Bin)",
            "value=(Bin",
        ]
        let result = canonicalRetentionArguments(spellings, file: file, interner: interner)
        #expect(result == [
            " va\u{0301}lue  =\(binary)", source, "((AnnotationRetention.RUNTIME))",
            "source=((SOURCE))", "((Bad))", "value=\(runtime)", "=\(binary)", "Bin=\(binary)",
            "(Bin)(Bin)", "value=(Bin",
        ])
        #expect(Array(result[0].utf8) == Array(" va\u{0301}lue  =\(binary)".utf8))
        #expect(canonicalRetentionArguments(spellings, file: nil, interner: interner) == spellings)
    }
}
