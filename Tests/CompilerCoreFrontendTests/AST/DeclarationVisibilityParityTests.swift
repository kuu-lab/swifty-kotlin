#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct DeclarationVisibilityParityTests {
    private struct Keyword {
        let name: String
        let modifier: Modifiers
        let visibility: Visibility
    }

    private static let keywords: [Keyword] = [
        .init(name: "private", modifier: .private, visibility: .private),
        .init(name: "public", modifier: .public, visibility: .public),
        .init(name: "internal", modifier: .internal, visibility: .internal),
        .init(name: "protected", modifier: .protected, visibility: .protected),
    ]

    @Test func modifierSubsetsMatchLegacyDiagnosticsAndEffectiveVisibility() throws {
        let subsets = (0..<16).map { mask in
            Self.keywords.enumerated().compactMap { index, keyword in
                mask & (1 << index) == 0 ? nil : keyword
            }
        }
        let source = subsets.enumerated().map { index, keywords in
            (keywords.reversed().map(\.name) + ["var p\(index): Int = 0"]).joined(separator: " ")
        }.joined(separator: "\n")
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        let file = try #require(ast.sortedFiles.first)
        try #require(file.topLevelDecls.count == subsets.count)
        #expect(ctx.diagnostics.diagnostics.isEmpty)

        for (index, declID) in file.topLevelDecls.enumerated() {
            guard case let .propertyDecl(property)? = ast.arena.decl(declID) else {
                Issue.record("Expected property p\(index)")
                continue
            }
            let keywords = subsets[index]
            let modifiers = Modifiers(keywords.map(\.modifier))
            #expect(ctx.interner.resolve(property.name) == "p\(index)")
            #expect(property.modifiers == modifiers)
            let legacyVisibility: Visibility = if modifiers.contains(.private) { .private }
            else if modifiers.contains(.internal) { .internal }
            else if modifiers.contains(.protected) { .protected }
            else { .public }
            #expect(Visibility(modifiers: property.modifiers) == legacyVisibility)
            #expect(Visibility(modifiers: property.modifiers.union(.final)) == legacyVisibility)

            let diagnostics = DiagnosticEngine()
            DeclarationPositionValidator(astArena: ast.arena, interner: ctx.interner, diagnostics: diagnostics)
                .validate(declID: declID, site: .file)
            // The legacy Swift walker used the first pair containing each modifier.
            let pairs = keywords.indices.flatMap { first in
                keywords.indices.dropFirst(first + 1).map { (keywords[first].name, keywords[$0].name) }
            }
            var partners: [String: String] = [:]
            var expected: [Diagnostic] = []
            for (first, second) in pairs {
                for (name, partner) in [(first, second), (second, first)] where partners[name] == nil {
                    partners[name] = partner
                    expected.append(error("KSWIFTK-SEMA-0402", "modifier '\(name)' is incompatible with '\(partner)'.", property.range))
                }
            }
            if modifiers == .protected {
                expected.append(error(
                    "KSWIFTK-SEMA-0400",
                    "modifier 'protected' is not applicable to 'top level property with backing field'.",
                    property.range
                ))
            }
            #expect(diagnostics.diagnostics == expected)
        }
    }

    @Test func accessorMatrixMatchesLegacyDiagnosticsAndPreservesDeclarationBoundary() throws {
        let accessors: [Keyword?] = [nil] + Self.keywords.map(Optional.some)
        let pairs = accessors.flatMap { getter in accessors.map { (getter, $0) } }
        let properties = pairs.enumerated().map { index, pair in
            """
            override var p\(index): Int = 0
                \(pair.0.map { $0.name + " " } ?? "")get() = field
                \(pair.1.map { $0.name + " " } ?? "")set(value) { field = value }
            """
        }
        let source = "class C {\n" + properties.joined(separator: "\n") + "\nfun after() = 1\n}"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseFile()
        #expect(parser.stream.atEOF())
        #expect(parser.lastConsumedToken?.range.end.offset == source.utf8.count)
        #expect(parser.diagnostics.diagnostics.isEmpty)

        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        let classID = try #require(ast.sortedFiles.first?.topLevelDecls.first)
        guard case let .classDecl(owner)? = ast.arena.decl(classID),
              let afterID = owner.memberFunctions.first,
              case let .funDecl(after)? = ast.arena.decl(afterID) else {
            Issue.record("Expected class C and its following function")
            return
        }
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        #expect(ctx.interner.resolve(after.name) == "after")
        #expect(after.range.start.offset == "class C {\n".utf8.count + properties.joined(separator: "\n").utf8.count + 1)
        try #require(owner.memberProperties.count == pairs.count)

        for (index, declID) in owner.memberProperties.enumerated() {
            guard case let .propertyDecl(property)? = ast.arena.decl(declID) else {
                Issue.record("Expected property p\(index)")
                continue
            }
            let (getter, setter) = pairs[index]
            let astGetter = try #require(property.getter)
            let astSetter = try #require(property.setter)
            #expect(ctx.interner.resolve(property.name) == "p\(index)")
            #expect(astGetter.visibility == getter?.visibility)
            #expect(astSetter.visibility == setter?.visibility)
            #expect(astSetter.range.end.offset < after.range.start.offset)

            for inherited in accessors.map({ $0?.visibility }) {
                let diagnostics = DiagnosticEngine()
                let validator = DeclarationPositionValidator(
                    astArena: ast.arena, interner: ctx.interner, diagnostics: diagnostics,
                    inheritedPropertyVisibility: { _ in inherited }
                )
                validator.validate(declID: declID, site: .nominal(.init(kind: .class, isLocal: false, ownerModifiers: [])))
                var expected: [Diagnostic] = []
                if let visibility = getter?.visibility, inherited.map({ visibility != $0 }) ?? (visibility == .private) {
                    expected.append(error("KSWIFTK-SEMA-0476", "getter visibility must be the same as property visibility.", astGetter.range))
                }
                if let visibility = setter?.visibility, let inherited,
                   visibility != inherited, visibility != .private, inherited != .public {
                    expected.append(error("KSWIFTK-SEMA-0477", "setter visibility cannot be more permissive than property visibility.", astSetter.range))
                }
                #expect(diagnostics.diagnostics == expected)
            }
        }
    }

    private func error(_ code: String, _ message: String, _ range: SourceRange) -> Diagnostic {
        Diagnostic(severity: .error, code: code, message: message, primaryRange: range, secondaryRanges: [])
    }
}
#endif
