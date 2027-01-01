import Foundation
import Testing

#if canImport(Testing)
@testable import CompilerCore

private struct TestRequirementFailure: Error, CustomStringConvertible {
    let description: String
}

func requireTestValue<T>(
    _ value: T?,
    _ message: @autoclosure () -> String
) throws -> T {
    guard let value else {
        throw TestRequirementFailure(description: message())
    }
    return value
}

extension Collection where Element == Diagnostic {
    var hasError: Bool { contains { $0.severity == .error } }
}

func diagnosticsForPath(
    _ path: String,
    in ctx: CompilationContext
) -> [Diagnostic] {
    guard let fileID = ctx.sourceManager.fileID(forPath: path) else { return [] }
    return ctx.diagnostics.diagnostics.filter { $0.primaryRange?.start.file == fileID }
}

func diagnosticsForPath(
    _ path: String,
    withCode code: String,
    in ctx: CompilationContext
) -> [Diagnostic] {
    diagnosticsForPath(path, in: ctx).filter { $0.code == code }
}

// `Testing.SourceLocation` must stay qualified: CompilerCore declares its own
// `SourceLocation`, so the bare name is ambiguous in any file that also does
// `@testable import CompilerCore`.

func assertHasDiagnostic(
    _ code: String,
    in ctx: CompilationContext,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) {
    assertHasDiagnostic(code, in: ctx.diagnostics.diagnostics, sourceLocation: sourceLocation)
}

func assertHasDiagnostic(
    _ code: String,
    in diagnostics: [Diagnostic],
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) {
    let found = diagnostics.contains { $0.code == code }
    #expect(found, "Expected diagnostic \(code), got: \(diagnostics.map(\.code))", sourceLocation: sourceLocation)
}

func assertNoDiagnostic(
    _ code: String,
    in ctx: CompilationContext,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) {
    assertNoDiagnostic(code, in: ctx.diagnostics.diagnostics, sourceLocation: sourceLocation)
}

func assertNoDiagnostic(
    _ code: String,
    in diagnostics: [Diagnostic],
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) {
    let found = diagnostics.contains { $0.code == code }
    #expect(!(found), "Unexpected diagnostic \(code), got: \(diagnostics.map(\.code))", sourceLocation: sourceLocation)
}

func assertDiagnosticCount(
    _ code: String,
    expected: Int,
    in ctx: CompilationContext,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) {
    assertDiagnosticCount(code, expected: expected, in: ctx.diagnostics.diagnostics, sourceLocation: sourceLocation)
}

func assertDiagnosticCount(
    _ code: String,
    expected: Int,
    in diagnostics: [Diagnostic],
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) {
    let count = diagnostics.filter { $0.code == code }.count
    #expect(count == expected, "Expected \(expected) diagnostic(s) with code \(code), got \(count). All diagnostics: \(diagnostics.map(\.code))", sourceLocation: sourceLocation)
}
#endif

@testable import CompilerCore

func makeRange(file: FileID = FileID(rawValue: 0), start: Int = 0, end: Int = 1) -> SourceRange {
    SourceRange(
        start: SourceLocation(file: file, offset: start),
        end: SourceLocation(file: file, offset: end)
    )
}

func makeToken(
    kind: TokenKind,
    file: FileID = FileID(rawValue: 0),
    start: Int = 0,
    end: Int = 1,
    leadingTrivia: [TriviaPiece] = [],
    trailingTrivia: [TriviaPiece] = []
) -> Token {
    Token(
        kind: kind,
        range: makeRange(file: file, start: start, end: end),
        leadingTrivia: leadingTrivia,
        trailingTrivia: trailingTrivia
    )
}

func repositoryFileSource(_ relativePath: String, file: StaticString = #filePath) throws -> String {
    var root = URL(fileURLWithPath: "\(file)").deletingLastPathComponent()
    while !FileManager.default.fileExists(atPath: root.appendingPathComponent("Package.swift").path) {
        let parent = root.deletingLastPathComponent()
        guard parent != root else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: relativePath])
        }
        root = parent
    }
    return try String(
        contentsOf: root.appendingPathComponent(relativePath, isDirectory: false),
        encoding: .utf8
    )
}

func diffCaseSource(_ name: String, file: StaticString = #filePath) throws -> String {
    try repositoryFileSource("Tests/SharedFixtures/Kotlin/\(name)", file: file)
}

@discardableResult
func withTemporaryFile<T>(
    contents: String,
    fileExtension: String = "kt",
    body: (String) throws -> T
) throws -> T {
    try withTemporaryFiles(contents: [contents], fileExtension: fileExtension) { paths in
        try body(paths[0])
    }
}

@discardableResult
func withTemporaryFiles<T>(
    contents: [String],
    fileExtension: String = "kt",
    body: ([String]) throws -> T
) throws -> T {
    var urls: [URL] = []
    for source in contents {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(fileExtension)
        try source.write(to: fileURL, atomically: true, encoding: .utf8)
        urls.append(fileURL)
    }
    defer {
        for url in urls {
            try? FileManager.default.removeItem(at: url)
        }
    }
    return try body(urls.map(\.path))
}

@testable import CompilerCore

func lex(
    _ source: String,
    interner: StringInterner = StringInterner(),
    diagnostics: DiagnosticEngine = DiagnosticEngine()
) -> (tokens: [Token], interner: StringInterner, diagnostics: DiagnosticEngine) {
    let lexer = KotlinLexer(
        file: FileID(rawValue: 0),
        source: Data(source.utf8),
        interner: interner,
        diagnostics: diagnostics
    )
    return (lexer.lexAll(), interner, diagnostics)
}

func lexInFixture(_ file: FileID, _ interner: StringInterner, _ source: String) -> (tokens: [Token], diagnostics: DiagnosticEngine) {
    let diagnostics = DiagnosticEngine()
    let tokens = KotlinLexer(file: file, source: Data(source.utf8), interner: interner, diagnostics: diagnostics).lexAll()
    return (tokens, diagnostics)
}

func lexerFixtureRange(_ file: FileID, _ start: Int, _ end: Int) -> SourceRange {
    SourceRange(start: SourceLocation(file: file, offset: start), end: SourceLocation(file: file, offset: end))
}

func parse(
    _ source: String,
    interner: StringInterner = StringInterner(),
    diagnostics: DiagnosticEngine = DiagnosticEngine()
) -> (arena: SyntaxArena, root: NodeID, diagnostics: DiagnosticEngine, interner: StringInterner, tokens: [Token]) {
    let lexed = lex(source, interner: interner, diagnostics: diagnostics)
    let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
    let parsed = parser.parseFile()
    return (parsed.arena, parsed.root, lexed.diagnostics, lexed.interner, lexed.tokens)
}

func charValues(in tokens: [Token]) -> [UInt32] {
    tokens.compactMap { token in
        guard case let .charLiteral(value) = token.kind else { return nil }
        return value
    }
}

@testable import CompilerCore

func memberCallExprIDs(
    named name: String,
    in ast: ASTModule,
    interner: StringInterner
) -> [ExprID] {
    let matches: [ExprID] = ast.arena.exprs.indices.compactMap { index in
        let exprID = ExprID(rawValue: Int32(index))
        guard let expr = ast.arena.expr(exprID),
              case let .memberCall(_, callee, _, _, _) = expr,
              interner.resolve(callee) == name
        else {
            return nil
        }
        return exprID
    }
    reportUncheckedMatches(matches, in: ast)
    return matches
}
