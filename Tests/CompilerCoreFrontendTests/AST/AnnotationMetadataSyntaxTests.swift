@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite
struct AnnotationArgumentLeanTests {
    @Test(arguments: [
        (#"@Marker("" + "a+b" + "") class Subject"#, [#""\u0061\u002b\u0062""#]),
        (#"@Marker(`message` = $$"a$x" + $$$"""b\q""") class Subject"#,
         [#"message="\u0061\u0024\u0078\u0062\u005c\u0071""#]),
        ("@Marker(\"\"\"A\r\nB\r\"\"\" + \"C\\t\") class Subject",
         [#""\u0041\u000a\u0042\u000a\u0043\u0009""#]),
        (#"@Marker(message = "\uD800" + "\uDC00" + "\uDFFF") class Subject"#,
         [#"message="\ud800\udc00\udfff""#]),
        (#"@Marker("a" +, $$"value $$name" + "!", ("b" + "c")) class Subject"#,
         [#""a"+"#, #"$$"value $$name"+"!""#, #"("b"+"c")"#]),
        (#"@Marker(, ], }, discarded < 1, last, ) class Subject"#,
         ["]", "}", "discarded<1", "last"]),
        ("@Marker([incomplete, second) class Subject", ["[incomplete,second"]),
        ("@Marker(1_000, 2L, 3u, 4uL, 5.0f, 6.0) class Subject",
         ["1_000", "2L", "3u", "4uL", "5.0f", "6.0"]),
        ("@Marker(`named` = 0xFF, value = 0b1010u, 7e2) class Subject",
         ["named=0xFF", "value=0b1010u", "7e2"]),
    ])
    func annotationArgumentsAndClosingPosition(source: String, expected: [String]) throws {
        let (tokens, interner, diagnostics) = lex(source)
        #expect(!diagnostics.hasError)
        try checkAnnotation(tokens, interner: interner, arguments: expected)
    }

    @Test(arguments: [
        (#"'\uD800'"#, UInt32(0xD800), #"'\ud800'"#),
        (#"'\uDC00'"#, UInt32(0xDC00), #"'\udc00'"#),
        (#"'\uDFFF'"#, UInt32(0xDFFF), #"'\udfff'"#),
        (#"'\''"#, UInt32(0x27), #"'\u0027'"#),
        (#"'\\'"#, UInt32(0x5C), #"'\u005c'"#),
        (#"'\r'"#, UInt32(0x0D), #"'\u000d'"#),
        (#"'\n'"#, UInt32(0x0A), #"'\u000a'"#),
        ("'a'", UInt32(0x61), "'a'"),
        ("'界'", UInt32(0x754C), "'界'"),
    ])
    func charArgumentsRoundTripCanonicalText(literal: String, value: UInt32, expected: String) throws {
        let (tokens, interner, diagnostics) = lex("@Marker(\(literal), named=\(literal)) class Subject")
        #expect(!diagnostics.hasError)
        #expect(tokens.filter { $0.kind == .charLiteral(value) }.count == 2)
        try checkAnnotation(tokens, interner: interner, arguments: [expected, "named=\(expected)"])
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: true
        ))
        let record = MetadataRecord(kind: .class, mangledName: "Subject", fqName: "fixture.Subject", annotations: [
            MetadataAnnotationRecord(annotationFQName: "fixture.Marker", arguments: parsed.annotation.arguments),
        ])
        let decoded = try #require(MetadataDecoder().decode(MetadataEncoder().serialize([record])).first)
        #expect(decoded.annotations == record.annotations)
        let argument = try #require(decoded.annotations.first?.arguments.first)
        let relexed = lex(argument)
        #expect(!relexed.diagnostics.hasError)
        #expect(relexed.tokens.map(\.kind) == [.charLiteral(value), .eof])
    }

    @Test(arguments: [(UInt32(0x1F600), "'😀'"), (UInt32(0x110000), "'?'"), (UInt32.max, "'?'")])
    func malformedWideCharTokenPreservesPreviousText(value: UInt32, expected: String) throws {
        let (original, interner, _) = lex("@Marker('a') class Subject")
        var tokens = original
        let index = try #require(tokens.firstIndex { $0.kind == .charLiteral(0x61) })
        tokens[index] = Token(kind: .charLiteral(value), range: tokens[index].range)
        try checkAnnotation(tokens, interner: interner, arguments: [expected])
    }

    @Test
    func nestedRangesAndSeparatorsAcrossChunks() throws {
        let nested = Array(repeating: "call([a,b],{a,b->a})", count: 11).joined(separator: ",")
        let first = "nested=outer(\(nested))"
        let arguments = [first] + (0 ..< 40).map { "value\($0)" }
        let (tokens, interner, diagnostics) = lex("@Marker(\(arguments.joined(separator: ", ")),,) class Subject")
        #expect(!diagnostics.hasError)
        try checkAnnotation(tokens, interner: interner, arguments: arguments)
    }

    @Test(arguments: [
        (#"@Marker("x" + "y", pending"#, [#""\u0078\u0079""#]),
        ("@Marker(pending", []),
        ("@Marker(", []),
    ])
    func unterminatedArgumentsConsumeInputAndKeepOnlyCompletedRanges(source: String, expected: [String]) throws {
        let (tokens, interner, _) = lex(source)
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: true
        ))
        #expect(parsed.nextIndex == tokens.endIndex)
        #expect(parsed.annotation.arguments == expected)
        #expect(parsed.annotation.constructionTokens == Array(tokens.dropFirst()))
    }

    @Test
    func mismatchedMultiDollarQuotesPreserveLiteralTokenText() throws {
        let (original, interner, diagnostics) = lex(#"@Marker($$"left" + "right", tail) class Subject"#)
        #expect(!diagnostics.hasError)
        var tokens = original
        let quote = try #require(tokens.lastIndex { $0.kind == .multiDollarStringQuote(dollarCount: 2) })
        tokens[quote] = Token(kind: .multiDollarStringQuote(dollarCount: 3), range: tokens[quote].range)
        try checkAnnotation(tokens, interner: interner, arguments: [#"$$"left"+"right""#, "tail"])
    }

    @Test
    func missingTokensPreserveArgumentTextAndClosingPosition() throws {
        let (original, interner, _) = lex(#"@Marker("left" + "right", tail) class Subject"#)
        var tokens = original
        let plus = try #require(tokens.firstIndex { $0.kind == .symbol(.plus) })
        tokens[plus] = Token(kind: .missing(expected: .symbol(.plus)), range: tokens[plus].range)
        let missingText = "<missing:\(TokenKind.symbol(.plus))>"
        try checkAnnotation(tokens, interner: interner, arguments: ["\"left\"\(missingText)\"right\"", "tail"])
    }

    private func checkAnnotation(_ tokens: [Token], interner: StringInterner, arguments: [String]) throws {
        let next = try #require(tokens.firstIndex { $0.kind == .keyword(.class) })
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: true
        ))
        #expect(parsed.nextIndex == next)
        #expect(parsed.annotation.arguments == arguments)
        #expect(parsed.annotation.constructionTokens == Array(tokens[1 ..< next]))
    }
}

@Suite
struct AnnotationArgumentListLeanTests {
    @Test
    func typeAnnotationsWithNewlinesAndCommentsPassFrontendValidation() throws {
        let (_, ctx) = try buildASTModule(
            from: """
            annotation class Marker
            typealias AfterNewline = @Marker
                (() -> Unit)?
            typealias AfterComment = @Marker/* gap */(name: Int) -> Unit
            """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError)
        try JVMSourceValidationPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test(arguments: [
        "@Marker (value: Int) -> Unit",
        "@Marker ((Int) -> Int)?",
        "@Marker(val value: Int)",
        "@Marker (var value: Int)",
        "@Marker (val",
        "@Marker(var",
        "@Marker (>() -> Unit)",
    ])
    func typeAnnotationLeavesOpeningParenForTypeParser(_ source: String) throws {
        let parsed = try parseAnnotation(source, typeContext: true)
        #expect(parsed.nextIndex == 2)
        #expect(parsed.annotation.constructionTokens?.count == 1)
        #expect(parsed.annotation.arguments.isEmpty)
    }

    @Test(arguments: [
        ("@Marker((Int) -> Int)", "?"),
        ("@Marker(value: Int)", " -> Unit"),
        ("@Marker (List<() -> Unit>)", " Int"),
        ("@Marker ({ value -> value })", " Int"),
        ("@Marker ([value -> value])", " Int"),
        (#"@Marker ("${value -> value}")"#, " Int"),
        ("@Marker (() -> Unit", ""),
        ("@Marker (", ""),
    ])
    func typeAnnotationConsumesArgumentListAndKeepsItsEnd(_ annotation: String, trailing: String) throws {
        let (tokens, interner, _) = lex(annotation + trailing)
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: Array(tokens.dropLast()), start: 0, interner: interner,
            allowUseSiteTarget: false, typeContext: true
        ))
        let constructionTokens = try #require(parsed.annotation.constructionTokens)
        #expect(constructionTokens.dropFirst().first?.kind == .symbol(.lParen))
        #expect(parsed.nextIndex == tokens.count - lex(trailing).tokens.count)
        #expect(parsed.nextIndex == 1 + constructionTokens.count)
    }

    @Test(arguments: [
        ("@Marker (value: Int) -> Unit", 1),
        ("@Marker(val value: Int)", 1),
        ("@Marker (var value: Int)", 1),
        ("@Marker ((Int) -> Int)?", 1),
    ])
    func declarationAnnotationConsumesTheSameGroup(_ source: String, argumentCount: Int) throws {
        let parsed = try parseAnnotation(source, typeContext: false)
        #expect(parsed.nextIndex > 2)
        #expect(parsed.annotation.arguments.count == argumentCount)
    }

    @Test
    func typeAnnotationCarriesDepthAndLookaheadAcrossBatches() throws {
        let parameters = Array(repeating: "Int", count: 32).joined(separator: ", ")
        let trailingArrow = try parseAnnotation("@Marker (\(parameters)) -> Unit", typeContext: true)
        #expect(trailingArrow.nextIndex == 2)

        let enclosedArrow = try parseAnnotation("@Marker (() -> \(parameters)) Int", typeContext: true)
        #expect(enclosedArrow.nextIndex == 2)

        let withTypeArgument = "@Marker (List<\(parameters), () -> Unit>) Int"
        let shieldedArrow = try parseAnnotation(withTypeArgument, typeContext: true)
        #expect(shieldedArrow.nextIndex == lex(withTypeArgument).tokens.count - 2)

        let incomplete = try parseAnnotation("@Marker (() -> \(parameters)", typeContext: true)
        #expect(incomplete.annotation.constructionTokens?.last?.kind == .eof)
        #expect(incomplete.nextIndex > 64)
    }

    private func parseAnnotation(
        _ source: String, typeContext: Bool
    ) throws -> AnnotationParsingSupport.ParsedAnnotation {
        let (tokens, interner, diagnostics) = lex(source)
        #expect(!diagnostics.hasError)
        return try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: false, typeContext: typeContext
        ))
    }
}

@Suite
struct AnnotationStringMetadataTests {
    static let literals: [(String, String)] = [
        (#""isReadOnly""#, "isReadOnly"),
        (#""""#, ""),
        (#""A\nB\t\"C\"\\\$""#, "A\nB\t\"C\"\\$"),
        (#""\uD800""#, decodeKotlinStringEscapes(#"\uD800"#)),
        (#""""A\nB""""#, #"A\nB"#),
        (#""""""""#, ""),
        (#"""" "quoted" """"#, #" "quoted" "#),
        (#"""""leading" end""""#, #""leading" end"#),
        (#"$$"isReadOnly""#, "isReadOnly"),
        (#"$$"""#, ""),
        (#"$$"""A\nB""""#, #"A\nB"#),
        (#"$$"""""""#, ""),
        (#"$$""" "quoted" """"#, #" "quoted" "#),
        (#"$$"literal $name and ${name}""#, "literal $name and ${name}"),
    ]

    @Test(arguments: literals, [false, true])
    func singleLiteralMetadataPreservesExactlyOneDelimiterPair(
        literal: (String, String), named: Bool
    ) throws {
        let prefix = named ? "message=" : ""
        let (tokens, interner, diagnostics) = lex("@Marker(\(prefix)\(literal.0)) class Subject")
        #expect(!diagnostics.hasError)
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: true
        ))
        #expect(parsed.annotation.arguments == [prefix + literal.0])
        let argument = try #require(parsed.annotation.arguments.first)
        let value = SemaAnnotationArgument.value(argument, parameterName: named ? "message" : nil)
        let extraction = try #require(extractKotlinStringLiteralContent(value))
        let decoded = extraction.isRaw ? extraction.content : decodeKotlinStringEscapes(extraction.content)
        #expect(decoded == literal.1)
    }

    @Test(arguments: [
        #""A" + name"#, #""A${"B"}C""#,
        #"$$"A$${"B"}C""#, #"$$"A$$name B""#,
    ])
    func nonliteralAndTemplateArgumentsKeepTheirTokenBoundaries(expression: String) throws {
        let (tokens, interner, diagnostics) = lex("@Marker(\(expression)) class Subject")
        #expect(!diagnostics.hasError)
        let parsed = try #require(AnnotationParsingSupport.parseAnnotation(
            from: tokens, start: 0, interner: interner, allowUseSiteTarget: true
        ))
        #expect(parsed.annotation.arguments == [expression.replacingOccurrences(of: " + ", with: "+")])
    }

    @Test(arguments: literals)
    func canonicalLiteralDecoderPreservesRawContentQuotes(literal: (String, String)) throws {
        let extraction = try #require(extractKotlinStringLiteralContent(literal.0))
        #expect((extraction.isRaw ? extraction.content : decodeKotlinStringEscapes(extraction.content)) == literal.1)
    }

    @Test(arguments: [
        (#"""abc"""#, #""abc""#, false),
        (#"$$"$$""#, "$$", false),
        (#"$$"""$$""""#, "$$", true),
        (#""""""quoted""""""#, #"""quoted"""#, true),
    ])
    func canonicalLiteralNeverGuessesLegacyProvenance(value: String, expected: String, isRaw: Bool) throws {
        let extraction = try #require(extractKotlinStringLiteralContent(value))
        #expect(extraction.content == expected)
        #expect(extraction.isRaw == isRaw)
    }

    @Test
    func frontendCacheRoundTripsCanonicalAnnotationsAndRejectsVersionFive() throws {
        try withTemporaryFile(contents: """
        class Flags {
            @get:JvmName("isReadOnly")
            val isReadOnly: Boolean get() = true
        }
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runFrontendSyntaxPhases(ctx)
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: root) }
            let cache = IncrementalCompilationCache(cachePath: root.path)
            let hash = cache.buildConfigurationHash(for: ctx.options)
            let snapshot = try #require(IncrementalFrontendState(context: ctx, buildConfigurationHash: hash))
            #expect(snapshot.version > 5)
            cache.computeCurrentFingerprints(for: [path])
            cache.saveState(dependencyGraph: DependencyGraph(), options: ctx.options, frontendState: snapshot)
            let current = IncrementalCompilationCache(cachePath: root.path)
            current.loadPreviousState()
            let restored = try #require(current.loadFrontendState(for: ctx.options))
            let annotations = restored.arenaSnapshot.declarations.compactMap { declaration -> [AnnotationNode]? in
                guard case let .propertyDecl(property) = declaration else { return nil }
                return property.annotations
            }.flatMap { $0 }
            #expect(annotations == [AnnotationNode(name: "JvmName", arguments: [#""isReadOnly""#], useSiteTarget: "get")])

            let file = root.appendingPathComponent("frontend.json")
            var old = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            old["version"] = 5
            try JSONSerialization.data(withJSONObject: old).write(to: file)
            try #require(IncrementalCacheTrust.writeIntegrityIndex(cachePath: root.path) != nil)
            let previous = IncrementalCompilationCache(cachePath: root.path)
            previous.loadPreviousState()
            #expect(previous.loadFrontendState(for: ctx.options) == nil)
        }
    }

    @Test(arguments: [false, true])
    func annotationArgumentFormatRequiresCanonicalMarker(current: Bool) throws {
        let legacy = [
            #"""abc"""#, #""""#, #"$$""abc"$$""#, #"$$"$$""#,
            #"""""A\nB"""""#, #"$$""""A\nB"$$""""#, #"$$"""$$""""#,
            #"message = ""key=value"""#, #"""key=value"""#, "constantName", "'x'",
        ]
        let canonical = [
            #""abc""#, #""""#, #"$$"abc""#, #"$$"""#,
            #""""A\nB""""#, #"$$"""A\nB""""#, #"$$"""""""#,
            #"message="key=value""#, #""key=value""#, "constantName", "'x'",
        ]
        let record = MetadataRecord(kind: .class, mangledName: "Legacy", fqName: "fixture.Legacy", annotations: [
            MetadataAnnotationRecord(annotationFQName: "fixture.Marker", arguments: current ? canonical : legacy, useSiteTarget: "get"),
            MetadataAnnotationRecord(annotationFQName: "fixture.NoArguments", arguments: []),
        ])
        let encoder = MetadataEncoder()
        let body = current
            ? encoder.serialize([record])
            : encoder.serialize([record]).replacingOccurrences(of: "|literalFormat:canonical", with: "")
        let bodyLine = try #require(body.split(whereSeparator: \.isNewline).last)
        let expected = record.annotations
        let decoded = MetadataDecoder().decode(body)
        if current {
            #expect(decoded.first?.annotations == expected)
        } else {
            #expect(decoded.isEmpty, "Reject the record instead of dropping or rewriting annotation arguments")
            let indexedBody = "kklib-metadata-v2\nrecords=1\nindex\n0\t\(bodyLine.utf8.count + 1)\tclass Legacy fq=fixture.Legacy schema=v1\nbody\n\(bodyLine)\n"
            #expect(MetadataDecoder().decode(indexedBody).isEmpty)
            #expect(MetadataDecoder().decode(Data(indexedBody.utf8)).isEmpty)
            #expect(IndexedMetadataFile(data: Data(indexedBody.utf8)) == nil)
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try #"{"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"LegacyProducer","metadata":"metadata.bin"}"#.write(
            to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8
        )
        try encoder.serializeCompactIndexedFixture([record], recordBodies: [Data((String(bodyLine) + "\n").utf8)])
            .write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)
        try withTemporaryFile(contents: "fun main() {}") { path in
            let consumer = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
            try runSema(consumer)
            let sema = try #require(consumer.sema)
            let symbol = try #require(consumer.symbol("fixture.Legacy"))
            let annotations = sema.symbols.annotations(for: symbol)
            if current {
                try #require(!consumer.diagnostics.hasError)
                #expect(annotations == expected)
            } else {
                #expect(consumer.diagnostics.diagnostics.contains {
                    $0.code == "KSWIFTK-LIB-0024" && $0.message.contains("rebuild the library")
                })
            }
        }
    }

    @Test
    func sourceAnnotationsSurviveMetadataExportAndLibraryImport() throws {
        let declarations = Self.literals.enumerated().map { index, literal in
            "@Marker(message = \(literal.0)) class Subject\(index)"
        }.joined(separator: "\n")
        let source = """
        package fixture
        import kotlin.jvm.JvmName
        annotation class Marker(val message: String)
        \(declarations)
        @Marker(message = "isRead" + "Only") class Concatenated
        @Marker(message = CONSTANT) class ConstantReference
        const val CONSTANT: String = "constant"
        class Flags {
            @get:JvmName("isReadOnly")
            val isReadOnly: Boolean
                get() = true
        }
        """
        let jvmNameStub = """
        package kotlin.jvm
        annotation class JvmName(val name: String)
        """
        let producer = try semaContext(from: [jvmNameStub, source], moduleName: "AnnotationProducer", includeStdlib: false)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let sema = try #require(producer.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "AnnotationProducer", interner: producer.interner, functionLinkNames: [:]
        ).filter { $0.fqName.hasPrefix("fixture.") }
        for (index, literal) in Self.literals.enumerated() {
            let record = try #require(records.first { $0.fqName == "fixture.Subject\(index)" })
            #expect(record.annotations.first { $0.annotationFQName == "fixture.Marker" }?.arguments == ["message=" + literal.0])
        }
        let flags = try #require(records.first { $0.fqName == "fixture.Flags.isReadOnly" })
        #expect(flags.annotations == [MetadataAnnotationRecord(
            annotationFQName: "kotlin.jvm.JvmName", arguments: [#""isReadOnly""#], useSiteTarget: "get"
        )])
        let concatenated = try #require(records.first { $0.fqName == "fixture.Concatenated" })
        #expect(concatenated.annotations.first?.arguments == [#"message="\u0069\u0073\u0052\u0065\u0061\u0064\u004f\u006e\u006c\u0079""#])
        let constant = try #require(records.first { $0.fqName == "fixture.ConstantReference" })
        #expect(constant.annotations.first?.arguments == ["message=CONSTANT"])

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try #"{"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"AnnotationProducer","metadata":"metadata.bin"}"#.write(
            to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8
        )
        try encoder.serializeCompactIndexed(records)
            .write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)
        try withTemporaryFile(contents: "fun main() {}") { path in
            let consumer = makeCompilationContext(inputs: [path], moduleName: "Consumer", searchPaths: [directory.path], includeStdlib: false)
            try runSema(consumer)
            try #require(!consumer.diagnostics.hasError, "\(consumer.diagnostics.diagnostics)")
            let imported = try #require(consumer.sema)
            for record in records where !record.annotations.isEmpty {
                let symbol = try #require(imported.symbols.lookup(
                    fqName: record.fqName.split(separator: ".").map { consumer.interner.intern(String($0)) }
                ))
                #expect(imported.symbols.symbol(symbol)?.flags.contains(.importedLibrary) == true)
                #expect(imported.symbols.annotations(for: symbol) == record.annotations)
            }
        }
    }
}

// The scanner must retain original slice indices and stop only at top-level
// separators, including when adjacent separators represent empty arguments.
extension AnnotationArgumentLeanTests {
    @Test
    func annotationTypeArgumentRangesKeepSliceOffsetsAndNestedCommas() throws {
        let lexed = lex("anchor A<B,C>, (D,E), F[G,H], I")
        let tokens = lexed.tokens.dropFirst().dropLast()
        let commas = tokens.indices.filter { tokens[$0].kind == .symbol(.comma) }
        try #require(commas.count == 6)
        #expect(LeanParser.annotationTypeArgumentRanges(tokens, diagnostics: lexed.diagnostics) == [
            tokens.startIndex..<commas[1],
            (commas[1] + 1)..<commas[3],
            (commas[3] + 1)..<commas[5],
            (commas[5] + 1)..<tokens.endIndex,
        ])
        #expect(LeanParser.annotationTypeArgumentRanges(tokens.prefix(0), diagnostics: lexed.diagnostics) == [])

        let emptyLexed = lex("anchor ,A,,B,")
        let empty = emptyLexed.tokens.dropFirst().dropLast()
        let starts = empty.indices.filter { empty[$0].kind == .symbol(.comma) }
        try #require(starts.count == 4)
        #expect(LeanParser.annotationTypeArgumentRanges(empty, diagnostics: emptyLexed.diagnostics) == [
            empty.startIndex..<starts[0],
            (starts[0] + 1)..<starts[1],
            (starts[1] + 1)..<starts[2],
            (starts[2] + 1)..<starts[3],
        ])
        let malformedLexed = lex("anchor A<B,C,D")
        let malformed = malformedLexed.tokens.dropFirst().dropLast()
        #expect(LeanParser.annotationTypeArgumentRanges(malformed, diagnostics: malformedLexed.diagnostics) == [
            malformed.startIndex..<malformed.endIndex,
        ])
    }
}
