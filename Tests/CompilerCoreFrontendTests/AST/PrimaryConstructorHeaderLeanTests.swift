#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct PrimaryConstructorHeaderLeanTests {
    @Test(arguments: [
        "class C",
        "class",
        "class C(val x: Int)",
        "class C : Base() { constructor(x: Int) }",
        "class C { private constructor(x: Int) }",
        "class `C`<T : Map<String, (Int) -> Any>> @pkg.Ctor<T>(listOf(1, 2)) private actual constructor()",
        "class C<T : @Ignored(other = ::constructor) U> @A private constructor()",
        "class C<T : constructor(: { 1 })> @A private constructor()",
        "class C @First @ @After private constructor()",
        "class C @field: @After protected constructor()",
        "class C @field:pkg.Ctor<@A(",
        "class C @Ctor<T(:)> @Next(1, (2), nested = Call(3)) internal constructor()",
        "class C @Ctor<T @Ignored private constructor()",
        "class C @Ctor(1, nested = Call(2)",
        "class C private @Ctor(\"a\" + \"b\", xs = [1, 2]) : Base()",
        "class C @Ctor(\"${f(1 > 0)}\") private constructor()",
        "class C @pkg.private private private constructor()",
        "class C constructor @After private constructor()",
    ])
    func scanMatchesPreviousSwift(source: String) throws {
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())
        try compareScan(tokens: tokens, classIndex: 0, interner: lexed.interner)
    }

    @Test(arguments: [
        ("@ClassMarker class C<T : Map<String, (Int) -> Any>> @pkg.Ctor(\"x\" + \"y\") private constructor(val x: T)", nil),
        ("class C : Base() { private constructor(x: Int) : this() }", nil),
        ("class C(val x: Int)", nil),
        ("class C private constructor(\n    value: Int\nclass Next {}", "KSWIFTK-PARSE-0004"),
        ("class C @field: , private constructor()\nclass Next {}", nil),
    ] as [(String, String?)])
    func astAndDiagnosticsMatchPreviousSwift(source: String, expectedDiagnostic: String?) throws {
        let parsed = parse(source)
        let node = try #require(parsed.arena.children(of: parsed.root).compactMap { child -> NodeID? in
            guard case let .node(id) = child, parsed.arena.node(id).kind == .classDecl else { return nil }
            return id
        }.first)
        let parserDiagnostics = parsed.diagnostics.diagnostics
        let builder = BuildASTPhase(diagnostics: parsed.diagnostics)
        let tokens = builder.collectTokens(from: node, in: parsed.arena)
        let classIndex = try #require(tokens.firstIndex { $0.kind == .keyword(.class) })
        let legacy = try compareScan(tokens: tokens, classIndex: classIndex, interner: parsed.interner)
        let decl = builder.makeClassDecl(from: node, in: parsed.arena, interner: parsed.interner, astArena: ASTArena())

        let explicitlyDeclared = legacy.stop < tokens.count && (
            tokens[legacy.stop].kind == .keyword(.constructor) || tokens[legacy.stop].kind == .softKeyword(.constructor)
        )
        let expectedModifiers = explicitlyDeclared
            ? Modifiers(legacy.modifiers.compactMap { builder.modifier(from: tokens[$0]) }) : []
        #expect(decl.primaryConstructorModifiers == expectedModifiers)
        #expect(decl.primaryConstructorAnnotations == legacy.annotations.map(\.parsed.annotation))
        #expect(decl.primaryConstructorAnnotations.map(\.constructionTokens) == legacy.annotations.map(\.parsed.annotation.constructionTokens))
        #expect(parsed.diagnostics.diagnostics == parserDiagnostics)
        #expect(parserDiagnostics.map(\.code) == (expectedDiagnostic.map { [$0] } ?? []))
    }

    @Test
    func annotationArgumentsSplitAtTopLevelAndFoldStringConcatenation() throws {
        let (ast, context) = try buildASTModule(from: #"""
        class C @Ctor("a" + "b", xs = [1, 2], nested = Call(3, 4)) private constructor()
        """#, includeStdlib: false)
        let decl = try #require(firstClassDecl(named: "C", in: ast, interner: context.interner))

        #expect(context.diagnostics.diagnostics.isEmpty)
        #expect(decl.primaryConstructorAnnotations.map(\.arguments) == [
            [#""\u0061\u0062""#, "xs=[1,2]", "nested=Call(3,4)"],
        ])
    }

    private struct LegacyScan {
        var stop = 0
        var modifiers: [Int] = []
        var annotations: [(start: Int, parsed: AnnotationParsingSupport.ParsedAnnotation)] = []
    }

    @discardableResult
    private func compareScan(tokens: [Token], classIndex: Int, interner: StringInterner) throws -> LegacyScan {
        let legacy = legacyScan(tokens: tokens, classIndex: classIndex, interner: interner)
        let scan = try #require(LeanParser.scanPrimaryConstructorHeader(
            tokens, afterClassAt: classIndex, interner: interner, diagnostics: nil
        ))
        #expect(scan.stopIndex == legacy.stop)
        #expect(scan.modifierIndices == legacy.modifiers)
        #expect(scan.annotations.map(\.start) == legacy.annotations.map(\.start))
        #expect(scan.annotations.map(\.end) == legacy.annotations.map(\.parsed.nextIndex))
        let annotations = scan.annotations.map {
            AnnotationParsingSupport.makePrimaryConstructorAnnotation(from: tokens, range: $0, interner: interner)
        }
        #expect(annotations == legacy.annotations.map(\.parsed.annotation))
        #expect(annotations.map(\.constructionTokens) == legacy.annotations.map(\.parsed.annotation.constructionTokens))
        return legacy
    }

    private func legacyScan(tokens: [Token], classIndex: Int, interner: StringInterner) -> LegacyScan {
        let builder = BuildASTPhase()
        var scan = LegacyScan(stop: classIndex + 1)
        var sawClassName = false
        var depth = BuildASTPhase.BracketDepth()
        while scan.stop < tokens.count {
            let token = tokens[scan.stop]
            if !sawClassName {
                switch token.kind {
                case .identifier, .backtickedIdentifier: sawClassName = true
                default: break
                }
            } else if depth.isAtTopLevel {
                switch token.kind {
                case .keyword(.constructor), .softKeyword(.constructor), .symbol(.lParen), .symbol(.colon), .symbol(.lBrace):
                    return scan
                case .symbol(.at):
                    if let annotation = AnnotationParsingSupport.parseAnnotation(
                        from: tokens, start: scan.stop, interner: interner, allowUseSiteTarget: false
                    ) {
                        scan.annotations.append((scan.stop, annotation))
                        scan.stop = annotation.nextIndex
                    } else {
                        scan.stop += 1
                    }
                    continue
                default:
                    if builder.modifier(from: token) != nil { scan.modifiers.append(scan.stop) }
                }
                depth.track(token.kind)
            } else {
                depth.track(token.kind)
            }
            scan.stop += 1
        }
        return scan
    }
}
#endif
